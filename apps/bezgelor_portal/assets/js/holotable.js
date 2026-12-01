// Holotable (docs/design/holotable.md).
//
// Holotable: pan and zoom of an instance map. The map and its markers are rendered by the server; this
// only moves the stage they sit on. Wheel or pinch zooms about the pointer, dragging moves, "Reset
// view" and a change of level start over. The zoom is given to CSS as --ht-inverse so markers keep
// their size on screen. While the page is placing something (data-placing), a click reports where on
// the image it landed.
//
// HolotableDraft keeps the draft change file in this browser (localStorage, one per instance) and
// gives it back to the page. HolotableFile reads a chosen file; HolotableCopy copies a text;
// HolotableDrafts marks the instances that have a draft here. HolotableVideo plays a YouTube
// recording once the reader asks for it, and reports the current time.

const MAX_ZOOM = 12
const DRAG_START = 4 // pixels a pointer moves before it counts as a drag, not a click

export const Holotable = {
  mounted() {
    this.level = this.el.dataset.level
    this.view = {zoom: 1, x: 0, y: 0}
    this.pointers = new Map()
    this.dragged = false

    this.el.addEventListener("wheel", (event) => {
      event.preventDefault()
      this.zoomAt(this.point(event), Math.exp(-event.deltaY * 0.0015))
    }, {passive: false})

    this.el.addEventListener("pointerdown", (event) => {
      if (event.target.closest("[data-ht-reset]")) return
      if (this.pointers.size === 0) this.dragged = false
      this.pointers.set(event.pointerId, {...this.point(event), start: this.point(event)})
    })

    this.el.addEventListener("pointermove", (event) => {
      const held = this.pointers.get(event.pointerId)
      if (!held) return
      const now = this.point(event)
      const moved = Math.hypot(now.x - held.start.x, now.y - held.start.y)
      if (!this.dragged && moved < DRAG_START && this.pointers.size === 1) return
      // Captured only once it is a drag: capturing at pointerdown would take the click from a marker.
      if (!this.el.hasPointerCapture(event.pointerId)) this.el.setPointerCapture(event.pointerId)
      this.dragged = true

      const other = [...this.pointers.entries()].find(([id]) => id !== event.pointerId)
      if (other) {
        const [, pivot] = other
        const before = Math.hypot(held.x - pivot.x, held.y - pivot.y)
        const after = Math.hypot(now.x - pivot.x, now.y - pivot.y)
        if (before > 0) this.zoomAt(pivot, after / before)
      } else {
        this.view.x += now.x - held.x
        this.view.y += now.y - held.y
        this.apply()
      }
      this.pointers.set(event.pointerId, {...now, start: held.start})
    })

    const release = (event) => this.pointers.delete(event.pointerId)
    this.el.addEventListener("pointerup", release)
    this.el.addEventListener("pointercancel", release)

    // A drag that ends over a marker must not select it.
    this.el.addEventListener("click", (event) => {
      if (event.target.closest("[data-ht-reset]")) {
        this.reset()
      } else if (this.dragged) {
        event.preventDefault()
        event.stopPropagation()
        this.dragged = false
      } else if (this.el.dataset.placing === "true") {
        // Placing: a click anywhere on the map, on a marker too, says "here".
        event.preventDefault()
        event.stopPropagation()
        const box = this.el.querySelector("[data-ht-stage]").getBoundingClientRect()
        this.pushEvent("place", {
          u: (event.clientX - box.left) / box.width,
          v: (event.clientY - box.top) / box.height,
        })
      }
    }, true)

    this.resize = new ResizeObserver(() => this.apply())
    this.resize.observe(this.el)
    this.apply()
  },

  // The server's patch rewrites the element, which drops the style set here.
  updated() {
    if (this.el.dataset.level !== this.level) {
      this.level = this.el.dataset.level
      this.view = {zoom: 1, x: 0, y: 0}
    }
    this.apply()
  },

  destroyed() {
    if (this.resize) this.resize.disconnect()
  },

  point(event) {
    const box = this.el.getBoundingClientRect()
    return {x: event.clientX - box.left, y: event.clientY - box.top}
  },

  zoomAt(point, factor) {
    const zoom = Math.min(MAX_ZOOM, Math.max(1, this.view.zoom * factor))
    const ratio = zoom / this.view.zoom
    this.view.x = point.x - (point.x - this.view.x) * ratio
    this.view.y = point.y - (point.y - this.view.y) * ratio
    this.view.zoom = zoom
    this.apply()
  },

  reset() {
    this.view = {zoom: 1, x: 0, y: 0}
    this.apply()
  },

  apply() {
    const stage = this.el.querySelector("[data-ht-stage]")
    if (!stage) return
    // The map may be moved until its edge is a quarter of the frame in, never out of sight.
    const size = this.el.clientWidth
    const clamp = (value) => Math.min(size / 4, Math.max(size * (0.75 - this.view.zoom), value))
    this.view.x = clamp(this.view.x)
    this.view.y = clamp(this.view.y)
    stage.style.transform = `translate(${this.view.x}px, ${this.view.y}px) scale(${this.view.zoom})`
    stage.style.setProperty("--ht-inverse", String(1 / this.view.zoom))
  },
}

const draftKey = (slug) => `bezgelor-holotable:${slug}`

// Storage may be blocked or full; the draft then lasts as long as the page, and Download keeps it.
const store = {
  get(key) {
    try { return window.localStorage.getItem(key) } catch (_error) { return null }
  },
  set(key, value) {
    try {
      value === null ? window.localStorage.removeItem(key) : window.localStorage.setItem(key, value)
      return true
    } catch (_error) {
      return false
    }
  },
}

export const HolotableDraft = {
  mounted() {
    this.handleEvent("ht:draft", ({slug, text}) => {
      if (slug === this.el.dataset.slug) store.set(draftKey(slug), text)
    })
    this.restore()
  },
  // A new server process (a restart, a lost connection) starts without the draft.
  reconnected() {
    this.restore()
  },
  restore() {
    const text = store.get(draftKey(this.el.dataset.slug))
    if (text) this.pushEvent("restore", {text})
  },
}

const MAX_FILE = 262144

export const HolotableFile = {
  mounted() {
    this.el.addEventListener("change", async () => {
      const file = this.el.files[0]
      this.el.value = ""
      if (!file) return
      if (this.el.dataset.busy === "true" && !window.confirm("Replace your changes with this file?")) return
      // One byte over is enough for the server to say it is too large.
      this.pushEvent("load", {text: await file.slice(0, MAX_FILE + 1).text()})
    })
  },
}

export const HolotableCopy = {
  mounted() {
    this.el.addEventListener("click", async () => {
      const source = document.querySelector(this.el.dataset.copy)
      if (!source) return
      try {
        await navigator.clipboard.writeText(source.textContent)
        this.el.textContent = "Copied"
      } catch (_error) {
        // Without clipboard access (plain http), select the text for a manual copy.
        window.getSelection().selectAllChildren(source)
        this.el.textContent = "Selected: copy it"
      }
    })
  },
}

export const HolotableDrafts = {
  mounted() {
    this.mark()
  },
  updated() {
    this.mark()
  },
  mark() {
    this.el.querySelectorAll("[data-ht-draft]").forEach((badge) => {
      badge.hidden = !store.get(draftKey(badge.dataset.htDraft))
    })
  },
}

// YouTube's player script, fetched the first time a reader loads a video.
let youtubeApi = null
const loadYouTube = () => {
  if (window.YT && window.YT.Player) return Promise.resolve(window.YT)
  if (youtubeApi) return youtubeApi
  youtubeApi = new Promise((resolve, reject) => {
    const before = window.onYouTubeIframeAPIReady
    window.onYouTubeIframeAPIReady = () => {
      if (before) before()
      resolve(window.YT)
    }
    const script = document.createElement("script")
    script.src = "https://www.youtube.com/iframe_api"
    script.onerror = () => {
      youtubeApi = null
      script.remove()
      reject(new Error("YouTube did not load"))
    }
    document.head.appendChild(script)
  })
  return youtubeApi
}

export const HolotableVideo = {
  mounted() {
    const mark = this.el.querySelector("[data-ht-mark]")
    this.wanted = null
    this.handleEvent("ht:seek", ({id, seconds}) => {
      if (id !== this.el.dataset.id) return
      if (this.ready) this.player.seekTo(seconds, true)
      else this.wanted = seconds
    })
    mark.addEventListener("click", () => {
      if (!this.ready) return
      this.pushEvent("video_time", {id: this.el.dataset.id, seconds: Math.floor(this.player.getCurrentTime())})
    })
    loadYouTube().then((YT) => {
      if (!this.el.isConnected) return
      this.player = new YT.Player(this.el.querySelector("[data-ht-frame]"), {
        host: "https://www.youtube-nocookie.com",
        videoId: this.el.dataset.youtube,
        width: "100%",
        height: "100%",
        events: {
          onReady: () => {
            this.ready = true
            mark.disabled = false
            if (this.wanted !== null) this.player.seekTo(this.wanted, true)
          },
        },
      })
    }).catch(() => {
      mark.textContent = "The video could not be loaded: type the time instead"
    })
  },
  destroyed() {
    if (this.player && this.player.destroy) this.player.destroy()
  },
}
