# The communicator call that could not be answered (2026-10-14)

Finding from the real client: logging in as Tester (character 1, Exile Warrior, level 14, Thayd)
shows a communicator call that cannot be answered. It is listed under missed calls (bottom
right) and answering it does nothing. Earlier calls worked.

## What the dev log shows (logs/dev.log.2, dev.log.3)

* At every login the client sends two `ClientCommunicatorAction` (2 bytes each) 10 ms **before**
  `ClientEnteredWorld`. The server dropped both: "[Quest] ... while not in the world" (09:18:25,
  09:38:28, 12:54:06, 15:14:12).
* Call 2099 is logged on every `ClientZoneChange` between WorldZones 122 / 1088 / 1089 (five times
  in 45 minutes).
* After call 2099 the client never sends a `ClientCommunicatorAction` for its quest. After the
  successful calls of the day it did (09:33:47-48 three engaged actions, 09:35:05 after call 7277).

## Call 2099

CommunicatorMessages row 2099: Flags 1 (started by the server), creature 19443, World 51,
WorldZone 29, delivers quest 4985, overlay 2. Text 182322: "This is Professor Earp! I'm trapped in
the Whistlewind Caverns! If anyone hears this, do not come in here alone. Send for help!" Quest
4985 needs level 12 and has no other prerequisite.

WorldZone 29 is the top of the chain 1089 -> 1088 -> 993 -> 29, so `Communicator.server_calls/3`
selects the row for every zone change below 29 and, since 4985 is never taken or Mentioned, it
qualified every time. Retail's trigger for it (a Carbine script) is not known.

## The three defects

1. **Early actions dropped.** The client evaluates the calls it indexes itself as soon as it has
   loaded a world: at login, and after every world change (the same window as `ServerChangeWorld`
   to `ClientEnteredWorld`). `QuestHandler.dispatch` needs the zone and the entity guid, which the
   world entry creates later, so the packets were dropped and the quests those calls offered
   were never Mentioned on the server. The client's list of missed calls (Datachron
   `BuildCallbackList`: quests in state Mentioned) and the server's disagreed.
2. **Server-started calls rang at every zone change** because the client does not always engage on
   them (2099).
3. **A stale Mentioned quest.** Tester's log holds 10457 "Crafting for the Exiles in Thayd"
   (Mentioned at 09:33:48, never accepted). It is delivered by call 7906 (creature 36404, Thayd,
   minLevel 10). It is the one entry a player can click and nothing happens.

## What the client sends and what the server must answer

`ClientCommunicatorAction` (0x0360): QuestId 15 bits, Engaged 1 bit. It is not an "answer": it is the
client reporting that a call it played offers a quest (Engaged 1; the client marks the quest
Mentioned) or that the offer stopped being valid (Engaged 0). There is no server reply in the
protocol; the server records Mentioned (`QuestLog.mention/2`) and sends `ServerQuestStateChange`
{quest, 5}. Answering is the client's: `CommunicatorLib.CallContact(quest)` (Datachron missed-call
list, HUDAlerts call button, QuestTracker) opens the quest dialog, and accepting sends
`ClientQuestAccept` with no item and no giver nearby, which the server allows for a Mentioned
quest or one a delivering call offers (`QuestLog.check_starter`).

## Fixes

* `Quest.EarlyCalls` + `QuestHandler.CommunicatorAction`: with a character selected and no entity
  yet, the action is kept in the session (last one per quest, at most 32). The world entry
  applies them to the loaded log and stores the result (`PlayerQuests.read/2`) before
  `ServerQuestInit` is built. After a world change `ServerQuestInit` is not sent (login only, since
  the Welcome-window fix), so the entry sends the `ServerQuestStateChange` packets instead. The
  in-world (same world) teleport keeps the entity and the zone, so its actions are handled
  directly: no drop there.
* `PlayerQuests.zone_entered/4`: each server-started call rings once per stay in the zone instance
  (`:rung_calls`), event `quest.communicator_call`.
* Designed values are in docs/design/designed-values.md (Quests).

## Tests

* `apps/bezgelor_world/test/quest/communicator_calls_test.exs` (unit): `EarlyCalls`, 2099 ringing
  once per stay and not for a Mentioned quest, and accepting the Mentioned 10457 with no giver.
* `apps/bezgelor_world/test/e2e/client_session_test.exs` (headless client, every packet through
  the real client's parser): the action sent after `ServerPlayerCreate` and before
  `ClientEnteredWorld` ends up in `ServerQuestInit` (byte-for-byte the expected
  `ServerQuestList`), is stored, and the missed call is answered with `ClientQuestAccept`; the same
  across a world change (state change, no `ServerQuestInit`); a server-started call rings once
  across zone changes.

## Not settled without the client

Accepting 10457 works on the server (it has no objectives, so it is Achieved at once and waits for
its receiver, WorldLocation2 42406). The log has no `ClientQuestAccept` for 10457 at all, so if
answering it still does nothing after this change the client is not sending the accept: its
dialog may need conditions we do not know (the quest has Flags 0x20004 and a crafting
content-finder type 5). The same goes for 2099: why the client plays no quest offer for it. See
the client-test issue for what to try.

## Second finding: the quest list arrived after the client had rung its calls (21:22 login)

After the first fix the call still could not be answered; pressing C sent nothing. The 21:22:34
login shows the early actions for quests **5312** and **9763**, both **completed** by Tester.

* CommunicatorMessages rows **2187** (creature 69953, World 51, minLevel 14, Exile, quest00 5312
  state00 0, delivers 5312) and **7423** (creature 67799, minLevel 10, quest00 9763 state00 0,
  delivers 9763) ring only while the quest is *not in the log* (the client's state 0).
* The client indexes its calls from the quest states it has. We sent ServerQuestInit in
  `WorldEntryHandler`, after ClientEnteredWorld, so while loading the client's log was empty: both
  rows qualified, it played the calls, marked the quests Mentioned and sent the actions. Then
  ServerQuestInit said both were complete, the quests were no longer offerable, and the call was
  left incoming with nothing behind it. The answer key (HUDAlerts `OnCallAlertBtn`) looks for a
  Mentioned quest in `Quest:GetCallbackList` and otherwise calls `CallbackLastContact()`, a client
  call that begins a dialog for the last contact's quest; with no offerable quest it does nothing,
  and nothing reaches the server. Datachron `BuildCallbackList`, the missed-call list, only lists
  Mentioned quests, so the same dead call showed there.
* NexusForever sends `QuestManager.SendInitialPackets` inside `SendPacketsAfterAddToMap`, the burst
  that follows ServerPlayerCreate, i.e. before the client reports ClientEnteredWorld.

**Fix:** at login `MapEntry` puts ServerQuestInit right after ServerPlayerCreate and the account
packets (NexusForever's place); `WorldEntryHandler` no longer sends it. Still login only (a second
one toasts "Episode Unlocked" again, see 2026-10-14-teleport-arrival-and-welcome.md). The early
actions that remain are the legitimate ones; they go out as ServerQuestStateChange.

**Verification:** e2e test: the quest list arrives right after ServerPlayerCreate, before
ClientEnteredWorld is sent (oracle-checked); the retained action then yields the state change and
ClientQuestAccept for the Mentioned quest returns Accepted. Whether the client now stays quiet at
login is for the client test (issue 398). The timing assumption (the client evaluates its calls
after the whole burst) is NexusForever's order, not something we saw in the client code.
