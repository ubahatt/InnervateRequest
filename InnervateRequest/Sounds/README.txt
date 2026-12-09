Your own sounds for Innervate Request
=====================================

Put .ogg sound files (Ogg Vorbis) in this folder using these exact names:

  ElectricalSpark.ogg   shows as "Electrical Spark"
  Custom1.ogg           shows as "Custom 1"
  Custom2.ogg           shows as "Custom 2"
  Custom3.ogg           shows as "Custom 3"
  Custom4.ogg           shows as "Custom 4"
  Custom5.ogg           shows as "Custom 5"

Then:
  1. Fully restart the game. A /reload doesn't pick up new files.
  2. Open /innreq config and choose the sound in any of the three Sounds
     dropdowns. Click Test to hear it.

Give a custom sound a better name in the dropdowns:
  /innreq sound name 1 Air Horn

If a file is missing or can't be played, the addon plays Ready Check
instead, so an alert is never silent.

You can also use a sound file from another addon's folder (WeakAuras, for
example) without copying it: choose "Custom ID..." in a dropdown and paste
its path, such as
  Interface\AddOns\WeakAuras\Media\Sounds\SomeSound.ogg

Updating the addon can replace this folder, so keep a copy of your sounds.
