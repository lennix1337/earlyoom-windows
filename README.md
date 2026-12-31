# earlyoom-windows

[![CI](https://github.com/lennix1337/earlyoom-windows/actions/workflows/ci.yml/badge.svg)](https://github.com/lennix1337/earlyoom-windows/actions/workflows/ci.yml)

**Ends the program that is eating the memory before Windows loses the screen.**

Linux has an out-of-memory killer, and [earlyoom](https://github.com/rfjakob/earlyoom) to act before it. Windows has neither. When it can promise no more memory, every program that asks for some fails, whoever took it. If that is the Desktop Window Manager, the screen goes black and only a restart brings it back, while the program that caused it may live on.

`earlyoom-windows` looks at the memory Windows can still promise five times a second. When less than 10% is left, it ends the largest program your rules allow, shows a notice and writes down what it did.

| Measured on Windows 11, 32 GB of RAM | |
|---|---:|
| A program taking 5 GB per second, ended after crossing the limit by | under 1 GB |
| Memory of the watch | 8 MB |
| CPU time in 15 s, two programs ended | under 0.01 s |

It is one native program with nothing to install beside it, written in [Blood](https://github.com/anomalyco/blood). It shares the idea of earlyoom, not its code.

## Install

There are no prebuilt binaries yet. The script downloads the pinned Blood compiler, checks its checksum, builds, runs the tests, installs to `~\.local\bin` and starts the watch now and at every logon. It needs PowerShell 7 as administrator, the Visual C++ Build Tools and Clang 16 or newer.

```powershell
git clone https://github.com/lennix1337/earlyoom-windows; cd earlyoom-windows; ./build.ps1 -Install -Options '--only cargo,rustc,node,python,\target\ --avoid \my-agent\'
```

To change the options, run it again. `./build.ps1 -Uninstall` removes everything but the log.

## Options

| Option | Default | Meaning |
|---|---:|---|
| `--min-free N` | 10 | Act when less than N per cent of the commit limit is free. |
| `--min-size N` | 300 | Leave programs under N MB alone. |
| `--only A,B` | everything | End only these. |
| `--avoid A,B` | none | Never end these. |
| `--log FILE` | `%LOCALAPPDATA%\earlyoom-windows\log.txt` | Where each action is written. |
| `--dry-run` | off | Say what would be ended, end nothing. |
| `--once` | off | Look once, act once if needed, and leave. |

A rule without `\` is a whole program name, with or without `.exe`. A rule with `\` is a piece of a path, such as `\target\`. For `--avoid` that piece can also be in the command line, because a script runs inside `node` or `python`.

See what your rules would choose now, without ending anything:

```powershell
earlyoom --once --dry-run --min-free 100 --only cargo,node,\target\
```

**Give it an `--only` list.** Without one it can end PowerShell and any program outside the Windows folder, your editor with unsaved work included. The desktop, the session, services of Windows and the watch itself are never ended.

## What to expect

- **It counts commit, not RAM.** Windows promises memory up to RAM plus page files. Programs can fail with half of the RAM free. That is the number watched here.
- **An ended program does not save anything.** Windows has no polite signal that works for every program.
- **A single request larger than what is left fails before any watch can act**, and it takes nothing with it. The danger is many requests in a row, and there it is in time.
- **Page files grow slowly.** If yours starts small, set its initial size to its maximum, so the limit does not wait for the disk.
- **Some memory is in no program's name:** the kernel, drivers and sections shared between programs. The log shows how much, as `outside programs`. It cannot choose a program by memory that Windows does not attribute to it.
- **Nothing to end is said once**, until memory comes back.
- The log has names, sizes and paths of programs. It never has command lines.

## How it is built

`src/choice.blood` has the rules, with their tests. `src/windows.blood` has the calls to Windows. `src/main.blood` has the options and the loop. `test/test.ps1` runs the built program against programs that take memory, in a folder of its own.

## License

MIT
