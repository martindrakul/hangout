# Changelog

## 2.0.0-beta1

A beta: Hangout's rooms are now your Battle.net group channels. 1.2.4 stays the regular release, and going back to it finds your old rooms where you left them.

- **Your Battle.net group channels are the rooms.** Each channel of each group or community you're in can be a tab, for example "gbb - lol" for the lol channel of a group whose short name is gbb. The first time, Hangout opens tabs for the group channels already in your chat (the ones in your chat channel list, like `1. gbb - lol`). If none are, it opens all of them, up to eight. Press **+** on the tab strip, or `/ho add <name>`, for the others. Your guild's own chat stays out of it.
- **Lines go through Battle.net.** Everyone in the group sees them in their normal game chat and in the Battle.net app, with or without Hangout. Nothing goes through hidden addon whispers any more, so there's no invite step, no member syncing and no "No player named" spam.
- **Who's in the group comes from Battle.net.** Add and remove people in the Battle.net app or the Communities window (J). `/ho create`, `/ho invite` and `/ho remove` point you there. Who's online is Battle.net's own presence, including people on the phone app, which show as mobile.
- **History comes from the group.** Lines from before you logged in, or from a different PC, are read from the channel's recent history.
- **Boss fights and battlegrounds:** the game hides group chat from addons and won't let them post. The conversation carries on in your chat tab as normal. Lines you type in Hangout wait and go out when the fight ends, and Hangout tells you the channel's chat number so you can send one straight away from normal chat (`/3 text`). When the fight ends, Hangout reads what it missed from the group's history.
- Long lines go out as several messages, split between words and never inside a link.
- When a group channel is already in your chat, Hangout doesn't copy its lines there a second time (in inline mode, or with copying to chat turned on).
- Right-click a tab for **Who's here** and **Remove this tab**. Removing a tab doesn't take you out of the group.
- New commands: `/ho groups` lists every group channel you're in, `/ho add <name>`, and `/ho hide [tab]`. The old `/ho channels` list of chat channels is now `/ho chatchannels`.
- Friends still on 1.2.4 see your lines in their chat, if they have the group channel in their chat, but not in their Hangout window.

## 1.2.4

- Old lines fade out of the window when the room goes quiet, like they do in Blizzard's chat. After a minute with nobody talking they fade away, and they all come back when someone talks, when you open the window or switch rooms, scroll, type in the box, or rest the mouse on the window. Change the wait in the settings panel ("Fade after") or with `/ho fade 30`, from 5 seconds to 10 minutes. `/ho fade off` (or "Fade old lines" in the settings panel) keeps every line up, as before.
- Undid the 1.2.3 change that turned `/hh /` into `/` in the normal chat box. Changing what's typed in Blizzard's chat box from an addon could get in the way of the game's own chat, so Hangout leaves that box alone again.

## 1.2.3

- When Enter or `/ho` opens your normal chat box with `/hh ` ready, typing `/` as the first key clears it and leaves just `/`, so `/w`, `/s`, `/reload` and other commands work without deleting `/hh ` first. This is skipped during boss fights and battlegrounds, because changing Blizzard's chat box then could get your own lines blocked.

## 1.2.2

These changes were meant for 1.2.1 but missed its upload.

- While the game is refusing our messages, the window says so ("chat blocked, lines are waiting") instead of looking idle, and says when they've gone out.
- Held lines go out the moment the block lifts, rather than up to two seconds later. Hangout watches for leaving combat, the encounter ending and zoning out.
- A battleground no longer empties the room. While the game refuses our messages we can't say hello either, so friends stopped hearing from us and everyone timed each other out. Nobody is taken offline over silence we caused.
- The "earlier" marker now sits above the lines it describes instead of in the middle of them.
- `/ho status` tells two things apart: whether the client flags chat as restricted, and whether anything is actually being refused.

## 1.2.1

- Hangout no longer refuses to send just because the client flags chat as restricted. It tries, and only backs off when the server actually turns the message away, so anything the restriction doesn't really cover now gets through. The notice about being blocked appears only when a message was genuinely refused.

- The chat lockdown notice now says what's actually happening: battlegrounds and arenas say so instead of calling it an encounter, both say when your line will go out, and it isn't repeated for every line you type.

## 1.2.0

- Several rooms at once, with a tab each. Click a tab to switch, press Tab in the message box to cycle, or `/ho switch <room>`. Up to eight, each with its own members and history.
- Two places for room lines to live: `/ho mode window` (the default) keeps the Hangout window, and `/ho mode inline` drops the window and writes room lines into your normal chat instead, styled like a channel line with the room name clickable to switch rooms.
- A minimize button. The window folds into a small box you can park anywhere, which lights up and counts what you haven't read when someone talks. Click it to open the window again, right-click to put it away. `/ho min` does the same from the chat box.
- A settings panel behind the gear button in the title bar, every row of which explains in a tooltip what it does and what changes when you turn it on: the colour Hangout draws itself in (Blizzard's own colour picker, right-click the swatch for the original orange), text size, background opacity, the whisper sound, emotes, alerts and the Enter key. Everything in it also has a command, like `/ho color ffb873`, `/ho font 14` and `/ho opacity 70`.
- Enter opens the Hangout box when the room is where you last talked, and goes straight back to the normal chat box the moment you say something anywhere else. Putting the window away hands the key back too. `/ho enter off` if you'd rather it never did this.
- Slash commands work in the Hangout box. `/wave`, `/sit`, `/reload`, another addon's commands: anything you can type in the normal chat box does the same thing here, because the line is handed to the game's own parser. Only lines that don't start with `/` are said in the room.
- Sending a line steps out of the box, the way the normal chat box does, so Enter opens it again for the next one. `/ho keeptyping on` leaves the cursor there instead.
- Alerts you can turn on: an unread count on each tab, and `/ho alerts taskbar on` to flash WoW in the taskbar while you're in another window.
- An Invite button in the window's title bar that fills in whoever you have targeted, right-click menus on the room tabs, and the member list with class colours and online status on the title-bar tooltip.
- Lines copied into your main chat now read like a channel line, `[Night Owls] Boa Woa: raid at 8`, and the room name is clickable.
- A short greeting the first time Hangout loads, and `/ho help` is now grouped by what you're trying to do.
- An invite that arrives while you're answering another one waits its turn instead of being lost.
- Animated Twitch Emotes now animate in the Hangout window. They were stopping on their first frame, because Twitch Emotes only advances the emotes in Blizzard's own chat windows. Hovering an emote also names it now, the way it does in normal chat.
- Picking an emote from the Twitch Emotes list no longer mangles the line. With a slash command in front, its own rebuild returned `<command> <emote>` and threw away everything typed in between, so `/hh hello guys :wav` arrived as the command and a wave; without one it repeated the words you had typed. Hangout now puts the line back the way you typed it, with the emote in place of the word you were completing, both in its own box and in Blizzard's chat boxes, and a stray `/hh` in front of a room message is dropped. `/ho emotefix off` leaves it alone.
- Your existing room and its history carry over as the first tab.

## 1.1.0

First release on CurseForge.

- New icon in the AddOns list.
- `/ho status` shows the version from the release.

## 1.0.1

- Twitch Emotes: the `:` emote picker now works in the Hangout box.
- Hand-typed `:kekw:` and `:kekw` show the emote picture, without touching links or times like 12:30.
- `/ho create` opens the window.

## 1.0.0

- Chat room for friends that sends each line as a hidden whisper, so it works when custom channels are broken.
- Invites, a shared member list, and online status.
- Item and quest links, with tooltips.
- Twitch Emotes support.
- Messages wait during boss-fight chat lockdowns and go out afterwards.
- `/ho cleanup` to leave piles of broken custom channels.
