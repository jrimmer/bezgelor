# Pictures of the public website

The public pages (home, features, news, download, community, the Workshop and help pages) show pictures of
the game. None of them is part of this repository: the server reads them from a folder of its own and
serves them at `/media/<file>` (`BezgelorPortalWeb.SiteImages`, `BezgelorPortalWeb.SiteImageController`).
A fresh checkout, or a server without the folder, shows every page whole, with a colour gradient in place
of each picture.

## Setting it up

1. Make a folder on the server and put the pictures in it, named as below.
2. Point `BEZGELOR_SITE_IMAGES_DIR` at it. Without the variable the folder is
   `$XDG_DATA_HOME/bezgelor/site-images` (`~/.local/share/bezgelor/site-images`).
3. Nothing else: there is no list to update and no restart is needed. A replaced picture shows at once
   (its address carries the file's modification time).

## Names

The file name says where a picture is shown. Each may be `.webp` (preferred), `.jpg`, `.jpeg`, `.png` or
`.avif`; names are lower case letters, digits and dashes.

| Name | Where | Shape |
|---|---|---|
| `hero-<anything>` | The home page's opening picture. Every `hero-` file is in the rotation, and each page load shows the next one. On a tablet or wider screen the picture fills a tall box with the text low on the left, so the subject is best in the upper right; on a phone the whole picture shows, fitted to the screen's width, with the text below it. A name ending in `-focus-<x>-<y>` (percentages across and down, as in `hero-thayd-focus-30-20.webp`) names the point to keep in view where a screen crops the picture; without it that point is 72% across and 35% down. | Wide, at least 1600 pixels across; `.webp`, `.png` or `.jpg` (the server reads its shape from the file) |
| `card-races`, `card-classes`, `card-combat`, `card-housing`, `card-paths`, `card-dungeons` | The six feature cards of the home page | 16:10, 640 pixels across is enough |
| `band-play` | Behind "Ready to play" on the home page | Wide |
| `band-final` | Behind the last call to play on the home page; the text is on the left | Wide |
| `header` | The page header of every other public page | Wide, a calm picture |
| `feature-vista`, `card-races`, `card-classes`, `feature-telegraph-raid`, `feature-skyplot`, `card-paths`, `card-dungeons` | The page headers of the Features pages (overview, races, classes, combat, housing, paths, dungeons); the combat and housing ones also sit behind their bands on the overview | Wide |
| `band-exiles`, `band-dominion` | Behind the two factions on the races page | Wide |
| `race-<race>` (`race-human` ... `race-chua`) | Race portraits on the overview and the races page; shown whole | Tall, a transparent background suits best |
| `class-<class>` (`class-warrior` ... `class-medic`) | The classes on the overview and the classes page | 16:9 |
| `path-explorer`, `path-soldier`, `path-scientist`, `path-settler` | The paths on the overview and the paths page | 16:9 |
| `feature-telegraph`, `feature-dodge`, `feature-decor`, `feature-plugs`, `feature-neighbours`, `feature-privacy`, `feature-adventures` | The items of the combat and housing pages, and the Adventures tile of the overview | 16:9 |
| `feature-las`, `feature-interrupt-armor` | Interface pictures on the combat page, shown at no more than their own size | Any |
| `feature-dungeon-<name>`, `feature-raid-<name>` | One per dungeon, adventure, expedition (`feature-dungeon-`) and raid (`feature-raid-`): the name as the game data spells it, in lower case with dashes (`feature-dungeon-they-came-from-fragment-zero`, `feature-dungeon-the-gauntlet`). Four keep shorter names: `feature-dungeon-stormtalon`, `feature-dungeon-protogames`, `feature-raid-redmoon`, `feature-raid-y83` | 16:8 |
| `band-final` | Also behind the last call on the Features overview | Wide |

On the Features pages an empty slot is not hidden: it shows a striped "Screenshot wanted" box with the slot's
name, so anyone can see which picture is missing and what to call it.

Any other file in the folder is ignored and never served.

## What a picture must not show

Player or character names (name plates, chat, the group frames), the game's interface where it can be
hidden, and logos (WildStar, NCSOFT, Carbine): crop a watermark off. The site must never look official;
the footer's notice that Bezgelor is an unofficial fan project stays on every page.

## Look

The pages put a dark gradient over each picture so text stays readable, and nothing on them moves: no fades,
no slideshow, no scroll effects. The style is in `apps/bezgelor_portal/assets/css/site.css`, scoped under
the public layouts' `.site` class, so the signed-in and admin pages are not affected.
