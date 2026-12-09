Innervate Request
=================
For World of Warcraft: Forever.

Lists the druids in your party or raid with their Innervate cooldown. Click a
druid to whisper them a request. Everyone in the group who runs the addon sees
who has already asked, and druids running it broadcast their exact cooldown.


Features
--------
- Druid list: every druid in your party or raid, with a cooldown bar and a
  status: Ready, Ready? (cooldown not seen yet, assumed ready), a countdown,
  Dead or Offline. Druids out of range are dimmed.
- One-click requests: click a druid (or their Ask button in the Classic skin)
  to whisper them your request message. Requests to the same druid are limited
  to one every 10 seconds, and to one request of any kind every 3 seconds.
- Shared requests: other players running the addon see "(Name asked)" next to
  a druid for 20 seconds after someone asks, so the same druid isn't asked
  twice.
- Exact cooldowns: druids running the addon report their real cooldown to the
  group. Without the addon, a druid's cooldown is usually unknown and shows as
  "Ready?" (Forever hides other players' spell casts from addons).
- Request popup for druids: when someone running the addon asks you, a raid
  warning appears with a sound, and their name lights up in a popup. Click
  their name in the popup to cast Innervate on them.
- "You got it" alert: if you asked for Innervate and then receive it, you get
  a sound and a chat message.
- Version check: tells you if someone in your group has a newer version.
- Two-word Forever names ("First Last") are fully supported.


Install
-------
Copy the InnervateRequest folder to:
  <WoW install>/<flavor>/Interface/AddOns/
For Forever the flavor folder is usually _forever_ (or _classic_beta_ on the
beta).

If the game marks the addon out of date, run this in game:
  /dump select(4, GetBuildInfo())
and put that number on the "## Interface:" line of InnervateRequest.toc.


Custom sound files
------------------
The "Electrical Spark" sound in the sound dropdowns is played from:
  Interface/AddOns/InnervateRequest/Sounds/ElectricalSpark.ogg
Put the .ogg file there with exactly that name, then fully restart the game
(a /reload doesn't pick up new files). It's the default sound for "When I
receive the Innervate I asked for".


Commands
--------
/innreq or /innervaterequest

  /innreq                      Show or hide the druid list
  /innreq show                 Show the druid list
  /innreq hide                 Hide the druid list
  /innreq config               Open the settings panel (also: /innreq options)
  /innreq lock                 Lock the druid list in place
  /innreq unlock               Unlock the druid list so it can be dragged
  /innreq scale <0.5-2>        Set the druid list's size
  /innreq sort name|cooldown   Sort druids by name or by time left
  /innreq skin modern|classic  Change the look of the druid list
  /innreq unavailable on|off   Show or hide dead and offline druids
  /innreq message <text>       Set your whisper. {name} = you, {druid} = the
                               druid. With no text, shows the current message.
  /innreq sound <alert> on|off    Turn an alert's sound on or off
  /innreq sound <alert> test      Play an alert's sound
  /innreq sound <alert> id <n>    Use game sound kit <n> for that alert
  /innreq sound <alert> file <n>  Use sound file ID <n> for that alert
                               <alert> is one of:
                                 ask       you ask a druid
                                 receive   someone asks you (druids)
                                 innervate you receive the Innervate you asked for
  /innreq popup                Druids: show or hide the request popup so you
                               can drag it into place (also: /innreq move)
  /innreq testreq              Druids: preview an incoming request
  /innreq debug                Print names, roster and recent addon messages
  /innreq reset                Restore all settings to defaults
  /innreq help                 List the commands in game


Settings panel (/innreq config)
-------------------------------
- Lock frame position
- Hide when not in a group
- Show dead and offline druids
- Show the request popup so I can move it (druids)
- Sort druids by: Name / Cooldown
- Skin: Modern / Classic
- Frame scale
- Whisper message
- Sounds: for each of the three alerts (I ask a druid, someone asks me,
  I receive my Innervate) a checkbox to turn it on or off, a dropdown to
  pick the sound, and a Test button. The dropdown's "Custom ID..." entry
  takes any sound ID: a plain number is a SoundKit ID, and an f in front
  (like f567478) is a file ID.


Skins
-----
- Modern (default): flat dark panel with a druid-orange header. Click a
  druid's row to send a request. The red bar empties as the cooldown runs out.
- Classic: tooltip-style window with Blizzard status bars and an Ask button on
  each row. Shows READY in green, READY? in grey, and a red bar that fills up
  as the cooldown runs out. A "~" before a timer means it's an estimate.
The skin only changes the druid list. The druid request popup looks the same
in both.


Moving the request popup (druids)
---------------------------------
The popup normally appears only when someone asks you for Innervate. To place
it ahead of time:
  1. Type /innreq popup (or tick the box in /innreq config). The popup
     appears with example entries.
  2. Drag it by its orange header. This works even when the frame is locked.
  3. Type /innreq popup again to hide it. The new position is saved.
This can't be done during combat. The toggle isn't saved, so the popup won't
still be showing the next time you log in.


Changelog
---------
1.5.1
- New: "Electrical Spark" sound, played from the addon's Sounds folder. It's
  in every sound dropdown and is the new default for the "you received your
  Innervate" alert.

1.5.0
- Merged the two 1.4.0 versions into one release.
- New: each of the three alert sounds can be picked from a dropdown in the
  settings panel, with a Test button and a "Custom ID..." entry.
- /innreq sound now takes ask, receive or innervate, so each alert can use
  its own sound ID.
- /innreq reset also restores the default sounds.

1.4.0
- New: skin option (Modern or Classic). /innreq skin, or the Skin button in
  the settings panel.
- New: druids can show the request popup on demand to move it. /innreq popup
  (or /innreq move), or the checkbox in the settings panel.
- /innreq reset now also moves the request popup back to its default spot.
- README rewritten with the full command list.
