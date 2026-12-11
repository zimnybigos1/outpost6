Outpost 6 translations
======================

Each folder here is a language, with one file in it:

  game.po   all of Outpost 6's own text: menus, buttons, messages, tooltips,
			and the names and descriptions of Outpost 6's own content
			(items, monsters, places...)

.po files are plain text (gettext's format). You can edit them in any text
editor or in Poedit. The game comes with Polish (pl/).

Each entry looks like this:

  #. HUD button          <- where the text is used
  msgid "Pause"          <- the English original (don't change this line)
  msgstr "Pause"         <- the text the game shows

Changing the English text
  Edit the msgstr lines in en/game.po. Other languages fall back to these.

Adding a language
  1. Copy the "en" folder and name the copy after the language code, for
	 example "pl", "de" or "pt_BR".
  2. In the header at the top of game.po, set "Language:" to the code, and
	 "X-Language-Name:" to the language's own name (for example "Polski").
     This is the name shown in Settings.
  3. Set "Plural-Forms:" for the language. For example, Polish uses:
     nplurals=3; plural=(n==1 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2);
  4. Translate the msgstr lines. Keep %s, %d, %.1f and the like: they are
     filled in by the game. An empty msgstr shows the English text.
  5. Choose the language in Settings > Game > Language (or Mods >
     Translations) and restart.

  Only languages with a game.po are offered in the game.

Where to put a language
  - here (the game's lang folder), or
  - your own translations folder: Mods > Translations > "Your folder" (it is
	in the game's user data folder), to keep your files apart from the
	game's;
  - or a mod (see below).

Imported content (Cataclysm: Bright Nights)
  Content imported from Cataclysm: Bright Nights (Mods > Import CBN content)
  is Bright Nights' own text, and it brings Bright Nights' translations with
  it, every language it has. They go in the imported mod's own folder
  (mods/bn/lang/<code>/cataclysm.mo in the game's user data folder), and are
  used along with the game's translation of the same language: pick Polish,
  and the imported content is in Polish too. A translation of the imported
  content for a language the game itself isn't translated into is kept but
  not offered.

  The download from GitHub is Bright Nights' source code, which has no
  translations: to get them, import a copy of the game itself (any recent
  release), or a zip with lang/po/<code>.po files in it. Mods > Translations
  says when the imported content has no translation for the language you
  picked; its text is then in English.

  To add one by hand, put the file (.po or .mo, for example from an
  installed Bright Nights: lang/mo/<code>/LC_MESSAGES/cataclysm-bn.mo) in a
  lang/<code>/ folder inside the imported mod's folder. Outpost 6 reads .po
  and .mo files, so a .mo needs no converting. To turn one into text for
  editing, use gettext's msgunfmt:
      msgunfmt cataclysm-bn.mo -o cataclysm.po
  (Poedit can also open and save it.)

  Bright Nights' translation is licensed CC BY-SA 3.0, like its content:
  keep its header (the translators' names) in the file.

Translations in a mod
  Put the files in a lang/<code>/ folder inside the mod (any .po or .mo
  files: all of them are read). When the mod is enabled, its entries are
  used with the language of the same code, and override the game's. A mod
  that brings a game.po adds a whole language.

Keeping translations up to date
  In debug mode, Debug > "Update language files" (or the command line
  godot --path . -- --update-lang) rewrites en/game.po from the game's code
  and its own content, and updates every language folder here:
  - existing translations are kept;
  - new strings are added with an empty msgstr;
  - translations that are no longer used are kept at the end, marked "#~".
