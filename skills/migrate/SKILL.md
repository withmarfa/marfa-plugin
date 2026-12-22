---
name: migrate
description: Bring a person's existing records into their Marfa. For each source, decide who owns the data afterwards, then choose a Marfa plugin's connector, a synced folder or a one-time import, and show the plan before the first sync or import. Use when someone wants to move notes, tasks, issues, files or other records from another app, a service, a directory or a file into Marfa.
---

# Migrate into Marfa

Get someone's existing material into their Marfa without leaving two places that both think they own it. For every source, decide who owns the data afterwards, then pick the route that keeps that owner.

A **Marfa plugin** is what an owner installs into a Marfa: a connector, a shared `common.*` type family, or both. This plugin, the one that carries these skills, is not a Marfa plugin.

The docs are the source of truth for the commands. Read the pages linked below before you run one, and follow them where they disagree with this file. The docs server bundled with this plugin is `marfa-docs`.

## 1. Inventory

List each source with:

- **What it is:** a service, a directory of files, or an app's export.
- **Who owns it after the move:**
  - **Still the other system.** The person keeps working there, and Marfa is a mirror.
  - **Marfa.** The person will work on it in Marfa from now on.
  - **Git.** The files live in a repository, which keeps their history.
- **How much there is,** and what would be lost if it went wrong.

## 2. Choose a route for each source

| Who owns the data afterwards | Route |
| --- | --- |
| Another service the person keeps using | A Marfa plugin's **connector**, read only where Marfa should not send changes back |
| Files that Marfa will own | A **synced folder** ([Sync a folder](https://docs.marfa.so/use/sync-a-folder)) |
| A file of records, or an export from an app being left behind, that Marfa will own and no connector reads | A **one-time file import** with `marfa items import` or `marfa rows import` (below). Nothing keeps syncing. Delete the file only if the person agrees |
| Files that git owns | Not a synced folder. The sync writes into the files, and a checkout can look like edits. Use a connector that reads the repository when one exists |

Rules that hold on every route:

- **One owner per record.** Never sync the same files through a folder and a connector, or through two folders.
- **A directory git tracks is the wrong place for a folder sync.** Adding the folder warns. Do not point it there.
- **Do not copy a service's issues into tasks by hand** when a connector can bring them. Relate the person's own records to the mirrored rows.
- **Leave out what is not the person's material:** build output, dependencies, scratch directories and machine-specific files.
- **Tags:** use only a tag already in use or one the person names, as `find-and-save` says. Never invent one to mark where records came from, such as `imported-from-files`: an import's source already says that.
- **Check before you create again.** After an error or a lost answer, look for what you already saved before you save it a second time (`find-and-save`, "Retry safely").

### Import a file

`marfa items import` writes a file's records as items of one type, and `marfa rows import` writes them as rows of a table, or of a new table. [Import a spreadsheet into a table](https://docs.marfa.so/use/import-a-spreadsheet), [Import a file as items](https://docs.marfa.so/use/import-items-from-a-file), [Export rows or items to a spreadsheet](https://docs.marfa.so/use/export-to-a-spreadsheet) and [Import and export file rules](https://docs.marfa.so/reference/import-and-export-files) give the steps and the rules. Choose item or row first, as `design-a-type` says.

- **Items go only into an existing type.** The import reads the type's fields and never makes a type. If none fits, use `design-a-type` first, and register it only after the person agrees.
- **Without the command line,** an agent connected to `<instance>/mcp/schema` (the `connect` skill says how) previews the same import with `marfa_import`, and saves it with `marfa_transfer` and `action: confirm` only after the person agrees.
- **Preview first.** Run it with `--preview`, which saves nothing, and show the person what is new, changed, unchanged or refused, with the reason for each refusal. Save only after they agree, by running it again with `--yes`: a run with no terminal and no `--yes` saves nothing.
- **Make a rerun change nothing.** Give an items import a stable `--as` name and a `--match-key` column, and a rows import a `--match-key` column of the table, so that a second run of the same file finds each record and changes none. Two files whose keys can repeat need two `--as` names.
- **Ask, don't guess.** When the import refuses a date that reads two ways, or a column that matches nothing, ask the person how the file writes its dates, or whether to map or skip the column. Use `--blanks clear` only when they want blank cells to clear values.
- **An items import can link each item to one already in Marfa,** such as each contact to its project: `--link <header>=<edge type>:<target>`, where the target is a type, whose title the cell matches, or `<type>/<field>`. It never makes the item it links to, so import those first. [Link imported items](https://docs.marfa.so/use/link-imported-items) has the rules. To link rows to items, give the table a column of type `item` holding the item IDs. `--new-table` makes no `item` columns, so create that `core.table` item with its columns first, then import into it.
- **Make a new table once.** A second run with `--new-table` makes a second table. Import later files, and rerun a stopped one, into the table the first run made.
- **After a stop or a partial import,** run the command the import prints again. With a key, it saves what was left and nothing twice. Without a key on rows, the same command would add the saved rows again, so do not run it: follow the note the import prints, which finishes with `--match-key` or undoes what was saved.
- **Undo is by batch or by item.** A rows import lists each batch it wrote, and `marfa rows undo` on one puts every row that batch added or changed back as it was. An items import lists the items it created: to take them back, move them to the bin only after the person agrees, with the preview that `find-and-save` describes.

`marfa items export` and `marfa rows export` write files that the same imports read back with `--match-id id`, which suits editing in a spreadsheet and importing again.

## 3. Keys, settings and secrets

- A script or a folder watch that runs on its own gets **a key of its own** that reaches only the types and edges that work needs. Never give it the person's full key. How to make a narrow key is [Manage keys for scripts and agents](https://docs.marfa.so/use/manage-keys). Never print a key, and never ask for one in the chat.
- **A connector does not get a key you mint.** It runs on a connector host, which mints its key, and it refuses a key made by hand. Do not put a key in the connector's environment. Settings and secrets go through `marfa plugins settings` and `marfa plugins secret`. A secret's value is never an argument and is never printed.
- **If the person has no connector host to run it on,** say so plainly. They can put one on a machine that stays on, as [Install a connector host](https://docs.marfa.so/use/install-a-connector-host) says, or choose a one-time import or a synced folder for now. Do not try to run the connector by hand.

## 4. Show the plan before the first sync

Before anything writes, show the person, in one short list:

- each source, its route, and who owns the data afterwards
- what is included, and what is deliberately left out
- for a script or a folder watch, what its key can write; for a connector, which host runs it
- what will appear in Marfa (types, tier, and roughly how many items)
- how to stop it and undo it: stop the job or pause the connector, revoke its key, and move its rows to the bin by their source; for a file import, undo its row batches or move the items it created to the bin

Go on only when they agree.

## 5. Follow the docs for the steps

Do not restate these pages, and do not invent a command they do not give:

- [Install a plugin](https://docs.marfa.so/use/install-a-plugin)
- [Give a connector its settings and secrets](https://docs.marfa.so/use/connector-settings)
- [Choose where a connector's records land](https://docs.marfa.so/use/map-a-connector)
- [Install a connector host](https://docs.marfa.so/use/install-a-connector-host)
- [Run a plugin's connector](https://docs.marfa.so/use/run-a-plugin-connector)
- [Pause or run a connector](https://docs.marfa.so/use/pause-or-run-a-connector)

After the first run, show the person what arrived and ask before you change it. Check that a second run of an unchanged source writes nothing, from the run's report rather than its exit code.
