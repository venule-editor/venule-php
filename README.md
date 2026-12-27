# venule-php

PHP and Blade for [Venule](https://github.com/venule-editor/venule).

```sh
ven plugin add venule-editor/venule-plugin-php
```

It brings colours for PHP and Blade, a language server for completion, problems and jumping around, and these commands:

| Keys | What they do |
| --- | --- |
| `Space a t` | run the test under the cursor. Failures are marked in the file, `]d` goes to the next one |
| `Space a T`, `Space a A`, `Space a r` | run the tests of this file, all tests, the last run again |
| `Space a j` | go from a class to its test and back, or make a missing test |
| `Space a n` | new class, interface, trait or enum, with the namespace from `composer.json` |
| `Space a a`, `Space a c` | pick an Artisan or Composer command, add to it and run it |
| `Space a f` | format with Pint |
| `Space o` | the whole output of the last run |

Tests run with Pest or PHPUnit, whichever is in `vendor/bin`. New PHP files start with their namespace and class.

## Language server

Install one of them. The first is used unless you choose another.

| Server | Install |
| --- | --- |
| Intelephense | `npm install -g intelephense` |
| PHPantom | `brew install phpantom-lsp`; not tried with Venule yet |
| Phpactor | see [its website](https://phpactor.readthedocs.io) |

## Settings

In `~/.config/venule/config.toml`:

```toml
[plugins.venule-php]
server = "phpactor"       # or "intelephense", "phpantom", "off"
fill_new_files = true     # namespace and class in new files
strict_types = false      # declare(strict_types=1) in new files
```

Shortcuts can be changed too, see [Plugins](https://github.com/venule-editor/venule/blob/main/docs/plugins.md#your-settings).

## Work on it

```sh
ven plugin add ~/code/venule-plugin-php     # links your folder
ven plugin test ~/code/venule-plugin-php    # runs the tests, no PHP needed
```
