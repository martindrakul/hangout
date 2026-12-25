# Hangout

Your Battle.net group channels in a chat window, with Twitch Emotes, item links, tabs and fading, for WoW Forever.

> **This is the 2.0 beta.** In 1.x, Hangout's rooms were its own, sent friend to friend as hidden whispers. In 2.0 the rooms are your Battle.net group channels. 1.2.4 stays the regular release, and going back to it finds your old rooms where you left them.

Every line goes through Battle.net, so the whole group sees it in their normal game chat and in the Battle.net app, whether they have Hangout or not. Hangout is the window around it: a tab per channel, emotes as pictures, clickable links, unread badges, a minimize box, and lines that fade when it's quiet.

## Install

Only you need Hangout. Friends without it still see every line in their own chat.

- **CurseForge app:** the 2.0 betas are uploaded as **Beta** files. In the app, right-click Hangout, choose **Release Type**, then **Beta**, and update.
- **By hand:** put the `Hangout` folder in your Forever AddOns folder, usually `World of Warcraft\_forever_\Interface\AddOns\`, then restart the game. Copies installed by hand don't update themselves.

Twitch Emotes v2 is optional. If you have it, emotes show up as pictures in Hangout.

## Getting started

1. Make a group in the Battle.net app (or join one), and give it a channel or two. In-game communities from the Communities window (J) work too.
2. Log in. The first time, Hangout opens a tab for each group channel you already have in your chat, the ones in your chat channel list like `1. gbb - lol`. If you have none there, it opens all of them, up to eight.
3. Press **+** on the tab strip to add another channel, or `/ho groups` to list them and `/ho add <name>` to add one.

Who's in the group is up to Battle.net: add and remove people in the app or the Communities window. A group with one channel is a tab under the group's name. A group with several gets one per channel, named with the group's short name, like **gbb - General** and **gbb - lol**. Your guild's own chat stays out of it.

`/ho help` lists every command, grouped by what you're trying to do.

## Talking

- `/ho` opens or closes the room. Type in the box at the bottom and press Enter. Sending steps back out of the box, like the normal chat box, so Enter opens it again for your next line. `/ho keeptyping on` keeps the cursor in the box instead.
- `/hh your message` talks to the room from the normal chat box. Typing in the channel's own chat number (`/3 hello`) works as well: it's the same channel.
- **Slash commands work in the Hangout box.** `/wave`, `/sit`, `/reload`, `/w Name hi`, another addon's commands: anything that works in the normal chat box works here. Only lines that don't start with `/` are said in the room, so `/dance` dances rather than being typed out.
- **Links:** click into the Hangout box, then shift-click an item, a quest in your quest log, or a link in chat. You can also type `/hh ` in normal chat and shift-click links there as usual. In the room, links can be clicked and show tooltips on hover.
- **Emote picker fix:** Twitch Emotes rebuilds your whole line when you pick an emote from its list, and gets it wrong when there's a slash command in front (`/hh hello guys :wav` loses the middle) or repeats your words when there isn't. Hangout repairs the line in its own box and in your normal chat boxes. `/ho emotefix off` if you'd rather it didn't.
- **Emotes:** with Twitch Emotes v2 installed, type `:` in the Hangout box to get the same emote picker as in normal chat. Emote words show up as pictures for everyone who has Twitch Emotes, animated ones included, and hovering one names it. Friends without it see the plain word.
- Key bindings: Options > Keybindings > AddOns > Hangout.

## Tabs

Up to eight group channels at once, each with its own tab and history.

- Click a tab to switch, or press **Tab** in the message box to cycle through them. The game is asked to keep the channel in front up to date, the way the Communities window does.
- Press **+** on the tab strip to add a group channel, or `/ho add <name>`. Part of the name will do, the channel's name too (`/ho add lol`).
- **Right-click a tab** to see who's there or remove the tab. Removing a tab doesn't take you out of the group, and **+** brings it back.
- `/ho rooms` lists your tabs with who's online and what you haven't read. `/ho switch <room>` brings one to the front.
- `/hh` always means the tab that's in front.
- Hover the window's title bar to see everyone in the group and who's online, or type `/ho who`. People on the Battle.net phone app count as online and show as mobile.
- Lines from before you logged in, or from another PC, are read from the channel's recent history.

## Where it shows up

- `/ho mode window` (the default) keeps room lines in the Hangout window.
- `/ho mode inline` has no window at all: room lines appear in your normal chat alongside Guild and Loot, written the way a channel line is written.

  ```
  [Night Owls] Boa Woa: raid at 8
  ```

  Click the room name to bring that room to the front. Talk with `/hh your message`, or press `/ho` (or Enter) to open the chat box already pointed at the room. There's no timestamp of Hangout's own, so the line matches whatever your chat settings already do.

When a group channel is already in your chat (it has a number, like `[1. gbb - lol]`), the game shows its lines there itself, so Hangout doesn't add a second copy, in inline mode or when copying lines to chat.

## The window

- `/ho` opens and closes it. Drag the title bar to move it, the corner to resize it, and `/ho reset` puts it back in the middle.
- **Minimize** (the `_` button) folds it into a small box. The box can be dragged anywhere, lights up when someone talks, and shows how many lines you haven't read. Click it to open the window again, or right-click to put it away entirely. `/ho min` does the same thing.
- **Enter** opens the Hangout box when the room is where you last talked, the same way WoW reopens whichever channel you used last. Say something in say, guild, a whisper or anywhere else and the key goes straight back to normal chat, and putting the window away hands it back as well. `/ho enter off` if you'd rather keep Enter for normal chat always.
- `/ho echo auto|always|never` decides whether lines are also copied into your main chat while you can't see the room. Channels that are in your chat already aren't copied, because the game shows them there. Copies read like a channel line, and the room name is clickable:

  ```
  [Night Owls] Boa Woa: raid at 8
  ```

  They don't carry a timestamp of Hangout's own, so they match whatever your chat settings already do.

## Settings

The gear button in the title bar opens a small panel with everything in it, and `/ho settings` does the same. Hover any row to see what it does and what changes when you turn it on. Each one is also a command if you prefer typing:

- **Colour:** click the swatch for Blizzard's colour picker, or `/ho color ffb873`. It colours room lines, room names, the tabs and the minimized box. Right-click the swatch (or `/ho color reset`) for the original orange.
- **Text size:** `/ho font 14`, anything from 8 to 24. Starts from whatever your chat font uses.
- **Background:** `/ho opacity 70` makes the window 70% solid, down to 10% for nearly see-through. The minimized box follows it.
- **Fade old lines** (on by default): when nobody has talked for a minute, lines fade out of the window like they do in Blizzard's chat. They all come back when someone talks, when you open the window or switch rooms, scroll, type in the box, or rest the mouse on the window. `/ho fade 30` changes the wait to 30 seconds (anything from 5 seconds to 10 minutes), `/ho fade off` keeps every line up.
- **Lines show up in** (the window or your normal chat), **whisper sound**, **Twitch emotes**, **fix the emote picker**, **Enter opens Hangout**, **keep typing after sending**, **unread badges**, **flash taskbar**, and **copy lines to chat**.

### Alerts

`/ho alerts` shows what's on. All of it is optional.

- **Unread badge** (on by default): the number of unread lines sits on the room's tab, and on the minimized box, which also lights up. `/ho alerts badge off` turns it off. Inline mode has nothing to count, since the lines are already in front of you.
- **Taskbar flash** (off by default): `/ho alerts taskbar on` blinks WoW in the Windows taskbar when a line arrives while you're in another window.
- **Sound** (on by default): the whisper sound plays for lines in a room you aren't looking at. `/ho sound off` turns it off.

## Fixing the channel mess

- `/ho chatchannels` lists every chat channel you're in.
- `/ho cleanup name` shows which channels starting with "name" would be left (name1, name2, name510, ...). Then `/ho cleanup name confirm` leaves them. General, Trade and the other built-in channels are never touched.
- `/ho fixchat` explains what to do when channels are greyed out and can't be selected. You rename a chat settings file while the game is closed.

## All commands

```
/ho                     show or hide the room
/hh <message>           talk in the room
/ho help                every command, grouped
/ho groups              every group channel you're in
/ho add <name>          show a group channel as a tab
/ho hide [tab]          stop showing a tab (you stay in the group)
/ho who                 who's in the group and who's online
/ho rooms               list your tabs
/ho switch <room>       bring a tab to the front
/ho mode window|inline  where room lines show up
/ho window              open the window
/ho min                 fold it into the small box
/ho settings            text size, background, sounds, alerts
/ho color [hex|reset]   the colour Hangout draws itself in
/ho font <8-24>         text size
/ho opacity <10-100>    how solid the background is
/ho fade on|off|<secs>  fade old lines when the room is quiet
/ho enter on|off        Enter opens the Hangout box after you talk here
/ho keeptyping on|off   stay in the box after sending a line
/ho alerts              unread badges and taskbar flashing
/ho echo auto|always|never   copy room lines to main chat
/ho sound on|off
/ho emotes on|off
/ho emotefix on|off     repair lines the emote picker rebuilds wrongly
/ho chatchannels        list your chat channels
/ho cleanup <name>      leave broken channels starting with <name>
/ho fixchat             help for greyed-out channels
/ho reset               put the window back in the middle
/ho status              connection details
/ho debug               show what Hangout is doing
```

## Limits

- **Boss fights, battlegrounds and arenas:** the game hides group chat from addons and won't let them post. The conversation keeps going in your chat tab, if the channel is in your chat. Lines you type in Hangout wait and go out when the fight or match ends, and Hangout tells you the channel's chat number so you can send one right away from normal chat (`/3 text`). When it ends, Hangout reads what it missed from the group's history and catches up.
- Each message can be up to 255 characters. Longer lines go out as several messages, split between words and never inside a link.
- Making groups, inviting and removing people happens in the Battle.net app or the Communities window (J), not in Hangout.
- Friends still on Hangout 1.x don't see these lines in their Hangout window, only in their chat (if they have the channel there).
