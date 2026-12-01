# Client messages with no handler, ranked for levels 1-15 (2026-11-30)

Question: which client-to-server messages can the stock client send that our server does not handle? The levelling bots send actions straight to the server, so they never exercise a UI control the server ignores. Production found two (Salvage 0x015E and Sell Junk 0x0167, both handled since 2026-11-30, bead bez-o64c). This is the rest of that list.

## Method

* Client messages: `message_table.csv` of the reverse-engineering workspace (1,132 messages: 731 server to client, 366 client to server, 35 in both directions).
* Handlers: the live handler table (`PacketRegistry`, 274 handlers) read from a running build at `dc0648bba`. A text search for the message names is not enough: the rate-limit list and the documentation also name unhandled messages (that is how the salvage gap hid). Messages handled by commits after `dc0648bba` (Sell Junk, `0x056F` BiInputKeySet, `0x0571`) are therefore listed here only if they were unhandled at that commit.
* UI senders: the Lua API reference (`docs/community/lua-api`: addon pages, the Lua-function to client-message mapping) and the binary trace notes in it.

## Counts

| | |
|---|---|
| Client-to-server messages | 366 (plus 35 that travel both ways) |
| Handled | 261 |
| Unhandled and named in our opcode table | 55 |
| Unhandled and not in our opcode table at all | 50 (ids below; not classified) |

The 50 unnamed ids are client-to-server messages we have no name or reader for: 0x0072 0x0073 0x00b6 0x00b9 0x00c8 0x00d7 0x00da 0x00ed 0x00fb-0x00fd 0x00ff 0x011b 0x011d 0x012d 0x0142 0x014c 0x01b0 0x0253 0x03e8 0x03f0 0x0411 0x0412 0x0439 0x043b 0x043e 0x0459 0x045c 0x0460 0x0463 0x04ed 0x0504 0x0512 0x0513 0x0522 0x0523 0x056e 0x057b 0x059f 0x068a 0x06e7 0x0701 0x076e 0x0795 0x07b6 0x0825 0x082c 0x082e 0x0865 0x0942. Not investigated: which UI sends them is not known (confidence: none).

## Ranking for a level 1-15 player

"Reachable" means a control, menu entry, command or keybind a level 1-15 player can use. Confidence is in that reading, not in the player-visible effect, which nobody has seen in a client.

| # | Message | What sends it | Reachable at 1-15 | What the player would see | Confidence |
|---|---|---|---|---|---|
| 1 | `0x035E` ClientQuestSetIgnore | Quest Log and Datachron "hide quest" (`Quest:ToggleIgnored`, traced) | yes, any quest | the quest is not hidden or does not stay hidden | high |
| 2 | `0x0365` ClientQuestRetry | the retry button on a failed or timed quest (no Lua path traced; sent by a window control) | yes, on any failed timed quest | Retry does nothing; the quest stays failed | medium |
| 3 | `0x071B` ClientRandomRollRequest | `/roll` (not traced in the docs) | yes, chat | no roll result in chat | medium |
| 4 | `0x068E` ClientPetSetStance | pet stance buttons (trace sends it) | yes, Engineers | stance buttons do nothing | medium |
| 5 | `0x017A` ClientAbilityBookActivateSpell | class trainer Buy button (`AbilityBook.ActivateSpell`, AbilityVendor page) | only if an ability is still unlearned: not verified | Buy does nothing | low, check first |
| 6 | `0x0552` ClientInspectPlayerRequest | Inspect in the player context menu (traced) | yes | no inspect window | high |
| 7 | `0x0177` ClientToggleWeapons | sheathe/draw weapons keybind (not traced in docs) | yes | weapons do not toggle on the server's view | medium |
| 8 | `0x017C` / `0x0150` Spend / ResetAttributePoints | Character window attributes (`GameLib`, traced) | only if attribute points exist in this build: not verified | Spend and Reset do nothing | low |
| 9 | `0x06D1` ClientSupportTicket, `0x0833` ClientSuggest | Help menu report and suggestion forms | yes | the report goes nowhere; the player thinks we got it (`/c bug` works) | medium |
| 10 | `0x00C3` / `0x015C` CC stun update / knockdown break | key-mashing out of a stun or knockdown | yes, from level 1 | cannot break out early; cannot see a difference | low |

Next tier, not ranked: `0x014E` ClientEntityInteractChair (sitting in a chair), `0x0173` ClientPvpToggleFlags, `0x0248` / `0x0249` combat log disable options, `0x07A5` ClientReplayLevelRequest (unknown sender), `0x0721` ClientCinematicWhiteOutFinished and the three cinematic camera subject messages (relevant to the Levian Bay arrival report 21 if the client waits on them: not checked), leaderboard requests, Credd exchange, Fortune, realm and character services (rename, appearance change, realm transfer), community housing, Steam achievements, `0x00C0` ClientLogoutConfirm (logout works today, so it is probably unneeded).

## Handlers that exist but do little

* `options_handler.ex` (ClientOptions 0x012B): "TODO: persist options to database; apply option effects". Options are accepted and dropped.
* `commodity_orders_handler.ex` and `item_auctions_handler.ex` in the protocol app acknowledge and return nothing ("marketplace not implemented"). There is a separate marketplace handler in the world app; which one wins for these two messages was not checked.
* `ClientQuestShare` is wired to `Group.QuestShare`, a TODO in the reference server; its behaviour was not checked.

## What this does not tell us

A message with no handler is a defect only if the UI can send it and the missing reply is visible. Items 5, 8 and 10 depend on game state I did not check. Nothing here was seen in a client. The 50 unnamed ids need the binary trace to say who sends them. The handler table came from `dc0648bba`; messages added later (Sell Junk, keybinds) are handled now.
