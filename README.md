# dw-gen

`dw-gen` makes diceware passphrases from the EFF long word list (7776 words). It
comes as two scripts that each work alone, one for bash and one for PowerShell.
Both embed the word list, check it by SHA256 on every run, take randomness only
from the operating system's CSPRNG, and pick words with the same unbiased
algorithm. Given the same bytes, both scripts produce byte-identical output.

| File | What it is |
|---|---|
| `dw-gen.sh` | Bash 4.4+ script. The word list is embedded after the `__WORDLIST__` line at the end. Sourcing it (`. dw-gen.sh`) only defines its functions (library mode). |
| `dw-gen-touch.sh` | Full-screen tap UI for phones (Termux) and mouse terminals. Not standalone: it sources `dw-gen.sh` from its own directory and uses its core and embedded list. See [Termux (Android)](#termux-android). |
| `dw-gen.ps1` | Script for Windows PowerShell 5.1 and PowerShell 7. The word list is embedded in a single-quoted here-string at the end. |
| `eff_large_wordlist.txt` | Unmodified reference copy of the EFF list, for `--wordlist` and for auditing. |
| `THIRD-PARTY-NOTICES.md` | Attribution and licence for the word list. |
| `tests/` | Test runners, a fixed byte stream (`stream.bin`) and the output both scripts must produce from it (`stream.expected`). `run-tests.sh` also drives `dw-gen-touch.sh` in a pseudo-terminal. |

## For AI agents: quick facts

- Entry points: `bash dw-gen.sh [flags]` and `powershell -NoProfile -File dw-gen.ps1 [params]` (or `pwsh`).
  `bash dw-gen-touch.sh` is an interactive full-screen UI for humans; it needs a
  terminal and is not meant for scripting.
- stdout carries only passphrases, one per line, LF-terminated. Everything else goes to stderr, including help, version, the self-test and the entropy report.
- Exit codes: `0` ok, `1` error (bad list hash, missing `/dev/urandom`, exhausted test stream, I/O), `2` usage error.
- Do not use `--test-random-source` / `-TestRandomSource` for real passphrases. It reads bytes from a file and prints `TEST MODE: NOT RANDOM`.
- The algorithm below is normative. The two scripts must stay byte-identical on `tests/stream.bin`.
- Don't print, log or store generated passphrases. Hand them straight to the user.

## Usage

```sh
bash dw-gen.sh                         # 1 passphrase, 7 words, prefix 1!A, no separator
bash dw-gen.sh --words 10              # 10 words (129.25 bits)
bash dw-gen.sh --min-entropy 128       # smallest word count giving >= 128 bits (10)
bash dw-gen.sh -n 5 -s - --no-prefix   # 5 passphrases, words joined by '-', no prefix
bash dw-gen.sh --entropy               # also report words/bits/length on stderr
bash dw-gen.sh --self-test             # built-in checks (about 3 s)
```

```powershell
powershell -NoProfile -File dw-gen.ps1
powershell -NoProfile -File dw-gen.ps1 -Words 10
pwsh -NoProfile -File dw-gen.ps1 -MinEntropy 128 -Entropy
powershell -NoProfile -File dw-gen.ps1 -Count 5 -NoPrefix -Separator:-
powershell -NoProfile -File dw-gen.ps1 -SelfTest
```

| bash | PowerShell | Meaning | Default |
|---|---|---|---|
| `-w`, `--words N` | `-Words N` | Exact word count, 1..64 | 7 |
| `-m`, `--min-entropy BITS` | `-MinEntropy BITS` | Smallest N with N x log2(7776) >= BITS (integer, 1..827). Combining it with `--words` is a usage error (exit 2). | |
| `-n`, `--count N` | `-Count N` | Number of passphrases, one per line, 1..10000 | 1 |
| `--prefix STR` | `-Prefix STR` | Text put before each passphrase | `1!A` |
| `--no-prefix` | `-NoPrefix` | No prefix. Combining it with `--prefix` is a usage error. | |
| `-s`, `--separator STR` | `-Separator STR` | Text between words | empty |
| `--entropy` | `-Entropy` | Report word count, bits, length and the attacker assumption on stderr | |
| `--wordlist PATH` | `-WordList PATH` | Read the list from PATH instead of the embedded copy. It must still match the EFF SHA256. | |
| `--self-test` | `-SelfTest` | Run the built-in checks (see [Tests](#tests)) | |
| `-h`, `--help` | `-Help` | Help on stderr | |
| `--version` | `-Version` | `dw-gen 1.0.0` on stderr | |
| `--test-random-source FILE` | `-TestRandomSource FILE` | **Hidden and for testing only. Not in `--help`.** Takes the random bytes from FILE, prints `TEST MODE: NOT RANDOM` to stderr, and exits 1 if FILE runs out of bytes. | |

PowerShell notes:

- The PowerShell script parses its own arguments, so it can return exit code 2
  for usage errors. Parameter names are case-insensitive, and `-Name value` and
  `-Name:value` both work. Names cannot be abbreviated.
- Windows PowerShell 5.1 started with `-File` rejects a bare `-` argument before
  the script runs. To use a hyphen separator there, write `-Separator:-`.
- If script execution is blocked, run it as
  `powershell -NoProfile -ExecutionPolicy Bypass -File dw-gen.ps1`.

## The algorithm (normative, identical in both scripts)

1. **Load the list.** Use the embedded copy or `--wordlist PATH`. Compute the
   SHA256 of the exact bytes: LF line endings and the final newline, as in EFF's
   file. It must equal
   `addd35536511597a02fa0a9ff1e5284677b8883b83e986e43f15a3db996b903e`, or the
   script dies with exit 1. A list with CRLF line endings fails this check, and
   the error message says why. Then check that there are exactly 7776 lines,
   each `^[1-6]{5}\t[a-z-]+$`. The word is the text after the tab.
2. **Pick each word.** Take two bytes `b0`, `b1` from the random source and set
   `v = b0*256 + b1` (0..65535). If `v >= 62208` (62208 = 8 x 7776), throw both
   bytes away and draw two new ones. Otherwise the word is entry
   `idx = v % 7776`. Because 62208 is an exact multiple of 7776, every index
   gets exactly 8 of the accepted values. The selection is therefore exactly
   uniform with no modulo bias. About 5.1 % of draws are rejected.
3. **Build the output.** `prefix + word_1 + sep + word_2 + ... + word_N`,
   followed by `\n`. Words keep their case from the list, which is all
   lowercase. Four words contain a hyphen (`drop-down`, `felt-tip`, `t-shirt`,
   `yo-yo`), and they are kept as they are.

Test vectors: bytes `00 00` give idx 0, `abacus`. `F2 FF` (62207) gives idx 7775, `zoom`.
`F3 00` (62208) is rejected, and so is `FF FF`.

The bytes are used strictly in order. With `--count`, passphrase 2 continues
from the byte after the last one passphrase 1 used. That is why both scripts
produce the same output from the same byte stream.

## Entropy

Each word adds log2(7776) = 12.925 bits. The table assumes the attacker knows
everything except the random choices: the list, the scheme, the word count, the
separator and the prefix.

| Words | Bits | Typical length with `1!A` and no separator |
|---:|---:|---:|
| 4 | 51.70 | ~31 |
| 5 | 64.62 | ~38 |
| 6 | 77.55 | ~45 |
| **7 (default)** | **90.47** | ~52 |
| 8 | 103.40 | ~59 |
| 9 | 116.32 | ~66 |
| 10 | 129.25 | ~73 |
| 11 | 142.17 | ~80 |
| 12 | 155.10 | ~87 |

(Average word length is 6.99 characters.)

**The prefix adds no entropy.** `1!A` is fixed and public. It exists only to
satisfy password rules that demand a digit, a symbol and a capital. A separator
adds no entropy either. Use `--min-entropy` or `--words` to pick the strength:
7 words (90 bits) is plenty for most online and offline uses. Use 10 words
(129 bits) for things like disk-encryption or password-manager master
passphrases, which must hold up for decades against offline attacks. Without a
separator, two different word sequences can in rare cases join into the same
string. That costs a negligible fraction of a bit and is ignored here.

## Randomness source

- **Linux (bash):** the kernel CSPRNG, read through `/dev/urandom` with
  `od -An -v -tu1 -N<k>` in bulk (512 bytes per refill; `-v` stops `od` from
  collapsing repeated lines into `*`). Before the first real draw the script
  reads 1 byte from `/dev/random`. On kernels 5.6 and later that read blocks
  only until the CSPRNG has been seeded, so the script never uses an unseeded
  generator early in boot. If `/dev/urandom` is missing, the script stops.
  There is no fallback to `$RANDOM`, `shuf`, `openssl` or python.
- **Windows (PowerShell):** `[System.Security.Cryptography.RandomNumberGenerator]::Create()`
  with `GetBytes`, which uses the OS CSPRNG through `BCryptGenRandom` (the
  system-preferred RNG) on both .NET Framework and .NET. The script uses
  `GetBytes` rather than `GetInt32` because `GetInt32` exists only in
  PowerShell 7 / .NET Core, and the two scripts must share one algorithm.
- **WSL1:** `/dev/urandom` is emulated by the WSL1 kernel layer, which takes its
  randomness from the Windows host.

### Virtual machines (VMware and others)

People often worry that a VM has "no real hardware noise". In practice that is
not the main risk. A Linux guest under VMware still seeds its CSPRNG from
several sources: interrupt and timing jitter, the jitter-entropy collector, and
the CPU's `RDRAND`/`RDSEED` instructions when the hypervisor exposes them to
the guest (check with `grep -o -m1 -w rdrand /proc/cpuinfo`). Virtualized device noise is only one of these
inputs. On Windows, `BCryptGenRandom` likewise mixes CPU and timing sources.

**The real VM risk is cloning or reverting to a snapshot.** A snapshot holds the
generator's internal state. Restore it twice, or start two clones, and both can
produce the same "random" bytes until the state gets reseeded. The VM Generation
ID was designed to fix exactly this:

- **VMware exposes it.** The VM Generation ID specification is supported by QEMU,
  VMware ESXi, Microsoft Hyper-V and Xen
  ([FreeBSD vmgenc(4)](https://man.freebsd.org/vmgenc(4)); also
  [Red Hat bug 1118834](https://bugzilla.redhat.com/show_bug.cgi?id=1118834)).
  ESXi records it in the VMX file as `vm.genid` / `vm.genidX`
  ([libvirt vmx patch](https://listman.redhat.com/archives/libvir-list/2021-August/221576.html)).
  On the VMware VM (virtual hardware `VMware20,1`) where this tool was tested, the Windows guest
  shows the device as "Microsoft Hyper-V Generation Counter", with hardware ID
  `ACPI\VMW0001` and compatible ID `VM_Gen_Counter`. That is the ACPI device the
  spec describes, so VMware exposes it to the guest firmware tables, which a
  Linux guest sees too.
- **Linux reseeds on it.** Linux 5.18 and later has a `vmgenid` driver
  ([drivers/virt/vmgenid.c](https://raw.githubusercontent.com/torvalds/linux/master/drivers/virt/vmgenid.c)).
  It matches ACPI IDs `VMGENCTR` and `VM_GEN_COUNTER`, and when the ID changes it
  calls `add_vmfork_randomness()`. That function mixes in the new ID and forces
  an immediate CSPRNG reseed, logging `crng reseeded due to virtual machine fork`
  ([commit history](https://git.zx2c4.com/linux-dev/log/drivers/virt/vmgenid.c?showmsg=1)).
  The kernel matches IDs as exact strings. The spec writes the compatible ID as
  `VM_Gen_Counter` while the driver table writes `VM_GEN_COUNTER`, and I did not
  find a source confirming how a VMware Linux guest resolves that difference.
  So check your own system: look for `vmgenid` under `/sys/bus/acpi/drivers/`,
  and after a revert look for that `dmesg` line. `--self-test` reports the
  ACPI device and whether the driver is loaded. Older kernels, WSL1 and
  containers do not have the driver.
- **Advice:** don't generate passphrases right after reverting a snapshot or
  starting a clone unless you have rebooted first, or you have confirmed the
  vmgenid reseed. A reboot reseeds from fresh boot-time entropy. Generating on
  a long-running VM that is never reverted is fine.

`--self-test` prints the kernel version and VM evidence: `sys_vendor`,
`systemd-detect-virt` when installed, any VM generation ID device
(`/sys/bus/acpi/devices/*/hid` or `modalias` containing `VMGENCTR`,
`VM_GEN_COUNTER`, `QEMUVGID` or `VMW0001`, or `/dev/vmgenid`), and on Windows
the OS version, the machine vendor and model, and the generation counter
device.

## Threats and hygiene

What the scripts do:

- Secrets are held only in shell variables, never in a child process's argv,
  in temp files, in here-strings or in heredocs. Bash before 5.1 writes
  here-strings and heredocs to temp files, so the bash script avoids them. Word
  selection uses only bash builtins and arrays. Random bytes reach bash through
  a pipe from `od`. Output goes through the `printf` builtin. The core turns off
  `set -x` locally, so tracing cannot echo secrets. Variables holding secrets
  are cleared after use, and consumed random bytes are overwritten in the
  buffer. A shell cannot guarantee memory wiping, though.
- `dw-gen-touch.sh` follows the same rules. It draws the passphrase with the
  `printf` builtin in the terminal's alternate screen, gives it to
  `termux-clipboard-set` only on stdin and only when you tap COPY, and on every
  exit (QUIT, Ctrl-C, TERM, HUP) clears it from its variables, clears the
  screen and the scrollback, and restores the terminal.
- The PowerShell script writes passphrases with `[Console]::Out.Write`, not to
  the pipeline, and builds them in a `StringBuilder` that is cleared afterwards.
  .NET strings are immutable, so copies can stay in memory until garbage
  collection.

What you must watch:

- **Terminal scrollback and session logs.** The passphrase stays in the
  terminal buffer. Clear it (`clear && printf '\e[3J'`, or close the window),
  and be aware of `script`, `tmux` or `screen` logging and terminal "save
  session" features.
- **PowerShell transcription and Script Block Logging.** If `Start-Transcript`
  or Group Policy transcription is on, console output, including the
  passphrase, is written to a transcript file. Module and Script Block Logging
  (event 4104) record script text. That covers the code but also any command
  line where you assign a passphrase to a variable. Check
  `HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell` on managed machines.
- **Clipboard managers and cloud clipboard.** If you pipe output to `clip`,
  `xclip` or `pbcopy`, the passphrase may land in clipboard history (Win+V),
  get synced across devices, or be read by other apps. Clear it afterwards.
- **Shoulder surfing and screen sharing/recording.** Generate passphrases while
  nobody is looking and nothing is recording.
- **Swap and hibernation.** Shell memory can be paged to swap or saved in a
  hibernation file. Encrypted swap and full-disk encryption reduce this risk.
- **Shell history.** Passphrases never appear on the command line. Don't paste
  them into one (for example `echo <passphrase> | ...`).
- **Redirecting to a file** (`> file`) puts the secret on disk. Do it only on
  purpose.

## When to use a password manager instead

For most accounts, let a password manager generate and store a random password.
You only need to remember a passphrase for the few secrets that cannot live
inside the manager: its master password, disk encryption, and the login of the
machine itself.

- **KeePassXC** has a diceware generator: `keepassxc-cli diceware -W 7`
  (optionally `-w eff_large_wordlist.txt`). The GUI generator has a Passphrase
  tab.
- **Bitwarden** has a passphrase generator in its apps and CLI
  (`bw generate --passphrase --words 7 --separator -`).

Use `dw-gen` when you want a small tool you can audit, with no dependencies, for
example on a fresh machine before the password manager is installed, or inside
an installer script (see the core block below).

## Termux (Android)

On a phone, `dw-gen-touch.sh` gives you a full-screen UI that you drive by
tapping, so you never type commands on the phone keyboard. It uses the same
core and the same embedded, SHA256-checked list as `dw-gen.sh`: it sources
`dw-gen.sh` from its own directory, so keep the two files together.

```text
TEST MODE: NOT RANDOM        90.47b 50ch
+-----+  words  +-----+ +-----+ +------+
|  -  |    7    |  +  | |  7  | |  10  |
+-----+ 90.47b  +-----+ +-----+ +------+
+-----------------+ +------------------+
| Prefix 1!A: on  | |    Sep: none     |
+-----------------+ +------------------+
+--------------------------------------+
|               GENERATE               |
+--------------------------------------+
1!Aabacuszoomthinningmundaneacclimateblu
rryupscale

+-----------------+ +------------------+
|      HIDE       | |       COPY       |
+-----------------+ +------------------+
+-----------------+ +------------------+
| CLEAR CLIPBOARD | |       QUIT       |
+-----------------+ +------------------+
Clipboard: other apps & keyboards see it
```

This is the 40 x 20 screen with Termux:API installed, from the test suite's
capture (test mode, fixed bytes). On screen the buttons are solid coloured
blocks three rows tall, drawn as boxes here. Outside test mode the first line
reads `dw-gen` and `90.47 bits, 52 chars`. The word count box shows the bits
for the chosen count. `7` and `10` are quick picks for 90 and 129 bits. The
passphrase wraps after a `-` or space where it can, otherwise mid-word. The
line breaks are not part of the passphrase. Without Termux:API there is only
HIDE and QUIT at the bottom, and the passphrase area is taller. The UI needs at
least 40 columns and 20 rows. It redraws when the terminal size changes, for
example when you rotate the phone or pinch to zoom.

- Tap **GENERATE** for a new passphrase. Changing the word count, prefix or
  separator clears the passphrase on screen, so what you see always matches the
  settings shown.
- When a long passphrase does not fit, the last line says
  `... tap here to see all`; tap it for a full-screen view, tap again to go back.
- **HIDE** / **SHOW** masks the passphrase. The UI also hides it when the
  terminal reports that it lost focus (xterm focus events). That is best effort:
  not every terminal sends them (not verified on Termux).
- **COPY** (only shown when `termux-clipboard-set` exists) puts the passphrase
  on the clipboard. Nothing is ever copied automatically. **CLEAR CLIPBOARD**
  replaces the clipboard with an empty string.
- **QUIT** clears the screen and the scrollback and restores the terminal. So
  do Ctrl-C and the session being closed.
- Keys work too, for desktop terminals and the Termux extra-keys row: `+`/`-`
  or the arrow keys, `7`, `0` (10 words), `p` prefix, `s` separator, `g` or
  Enter generate, `h` hide/show, `v` full view, `c` copy, `x` clear clipboard,
  `q` quit. `bash dw-gen-touch.sh --help` lists them.

### Install

1. **Install Termux from [F-Droid](https://f-droid.org/packages/com.termux/)**
   (or the project's GitHub releases), not from the Google Play Store. The
   Termux project recommends these builds. The Play Store listing fell years
   behind because of Play's target-SDK rules, and the Play build the project
   publishes now is described as experimental. Termux and its add-ons
   (Termux:API, Termux:Widget) are signed with one key per source, so all of
   them must come from the same source or they will not work together.
2. Open Termux once and update: `pkg upgrade`. Termux ships bash 5 and GNU
   coreutils (`od`, `sha256sum`, `stty`); if `od` or `sha256sum` is missing,
   run `pkg install coreutils`.
3. **Get the scripts onto the phone**, into Termux's private home directory
   (other apps cannot change files there; they can change files in shared
   storage):
   - over the network, if you keep this folder in a git repository:
     `pkg install git`, then `git clone <your repository URL> ~/dw-gen`;
   - or by copying: put `dw-gen.sh` and `dw-gen-touch.sh` in the phone's
     `Download` folder (USB cable or similar), run `termux-setup-storage` and
     allow storage access, then
     `mkdir -p ~/dw-gen && cp ~/storage/downloads/dw-gen.sh ~/storage/downloads/dw-gen-touch.sh ~/dw-gen/`.
     Delete the copies in `Download` afterwards.

   The files must keep LF line endings (the repository's `.gitattributes`
   enforces that). Compare `sha256sum ~/dw-gen/*.sh` with the same command on
   the computer you copied from.
4. Check the phone once: `bash ~/dw-gen/dw-gen.sh --self-test` (list hash,
   test vectors, chi-square over the phone's `/dev/urandom`).
5. Run it: `bash ~/dw-gen/dw-gen-touch.sh`.

**One-tap launch from the home screen (Termux:Widget).** Install the
Termux:Widget app from the same source as Termux, then in Termux:

```sh
mkdir -p ~/.shortcuts
printf '%s\n' '#!/data/data/com.termux/files/usr/bin/bash' 'exec bash ~/dw-gen/dw-gen-touch.sh' > ~/.shortcuts/dw-gen
chmod 700 ~/.shortcuts ~/.shortcuts/dw-gen
```

Add the Termux:Widget widget to the home screen and pick `dw-gen` (or long-press
the widget app's icon and pin the `dw-gen` shortcut, where the launcher offers
it). One tap opens a Termux session running the UI; QUIT ends the script and
the session closes with it.

**Copy (Termux:API).** Install the Termux:API app (same source as Termux) and
run `pkg install termux-api`. The COPY and CLEAR CLIPBOARD buttons appear only
when `termux-clipboard-set` is installed. The passphrase is written to that
command's standard input by the bash `printf` builtin, never put on a command
line. If the Termux:API app itself is missing, termux-api commands hang, so
the copy is given up after 10 seconds (`timeout`).

### Phone-specific risks

- **Clipboard.** Anything on the clipboard can be seen by the keyboard app
  (IME), by clipboard-manager features (Gboard and Samsung keyboards keep a
  clipboard history, and some sync it to the cloud), and by whichever app is in
  the foreground. Prefer typing the passphrase over copying it. If you copy,
  paste it at once and then tap CLEAR CLIPBOARD; also delete it from the
  keyboard's clipboard history, which CLEAR CLIPBOARD cannot reach. Some
  Android versions clear the clipboard after a while, but don't rely on that.
- **Screenshots, screen recording, the recents thumbnail and casting.** Termux
  cannot block them: it does not set Android's `FLAG_SECURE`, and a script
  cannot set it. Android takes a thumbnail of the screen when you switch apps,
  and screenshots, screen recorders, screen sharing and casting see everything.
  Tap HIDE (or QUIT) before you leave Termux. The automatic hide on focus loss
  may come too late for the thumbnail, or not at all.
- **Keyboard apps.** Generating needs no typing, so the keyboard never sees the
  passphrase here. It does see it when you later type it into another app; use
  the keyboard's incognito mode, or a keyboard without network access or cloud
  sync and with learning turned off.
- **Shoulder surfing.** The screen is bright and readable from the side; HIDE
  until you need to read the passphrase.
- **The rest of [Threats and hygiene](#threats-and-hygiene)** applies too. The
  UI runs in the terminal's alternate screen, which has no scrollback, and it
  clears both screens and the scrollback on exit, but Termux's "Share
  transcript" or "Copy" on a long press would include what is on screen.

### Other Android options (not built)

1. **Single-file offline HTML page** using `crypto.getRandomValues`, with the
   same rejection algorithm and the list embedded and hash-checked through
   `crypto.subtle.digest`. Estimated effort: 0.5-1 day. Risks: browser
   extensions, the browser keeping the page in history or cache, and
   autofill/clipboard.
2. **Native Kotlin APK** (`SecureRandom`, list in assets, `FLAG_SECURE` against
   screenshots). Estimated effort: 2-4 days, plus setting up a signing key and
   a distribution channel.

## Flow of control

```mermaid
flowchart TD
    A[start] --> G{bash >= 4.4?}
    G -- no --> X1[exit 1: needs bash 4.4]
    G -- yes --> P[parse flags]
    P -- bad flag / --words + --min-entropy / out of range --> X2[exit 2: usage]
    P -- --help / --version --> H[print to stderr, exit 0]
    P --> U{/dev/urandom exists? *}
    U -- no --> X1b[exit 1]
    U -- yes --> L["dw_load_list: embedded (after __WORDLIST__) or --wordlist"]
    L --> V{SHA256 ok, 7776 lines, ddddd TAB word?}
    V -- no --> X1c[exit 1: hash mismatch / CRLF / bad line]
    V -- yes --> S{--self-test?}
    S -- yes --> ST[list checks, vectors, entropy math, chi-square, env report] --> X3[exit 0 or 1]
    S -- no --> R{--test-random-source?}
    R -- yes --> TM[stderr: TEST MODE: NOT RANDOM; source = FILE]
    R -- no --> RS["source = /dev/urandom (first read 1 byte of /dev/random)"]
    TM --> W
    RS --> W
    W[for each passphrase: dw_passphrase] --> D[draw 2 bytes, v = b0*256+b1]
    D --> J{v >= 62208?}
    J -- yes --> D
    J -- no --> I[word = list v mod 7776]
    I --> K{N words?}
    K -- no --> D
    K -- yes --> O["printf prefix + words joined by separator to stdout"]
    O --> E{--entropy?}
    E -- yes --> ER[report words, bits, length, assumption to stderr]
    E -- no --> Z[exit 0]
    ER --> Z
    D -. stream exhausted / od fails .-> X1d[exit 1]
```

\* PowerShell has no `/dev/urandom` check. It creates a
`RandomNumberGenerator` instead, and the rest of the flow is the same.

When `dw-gen.sh` is sourced instead of run, it stops after defining its
functions, just before `dwg_main` (library mode); nothing in the chart above
runs.

### Flow of control: `dw-gen-touch.sh`

```mermaid
flowchart TD
    A[start] --> G{bash >= 4.4?}
    G -- no --> X1[exit 1]
    G -- yes --> F{dw-gen.sh next to this script, with library mode?}
    F -- no --> X1a[exit 1: never sources an old dw-gen.sh, which would run its CLI]
    F -- yes --> SRC[". dw-gen.sh (defines the core; returns before dwg_main)"]
    SRC --> PIN{core functions defined, DW_LIST_SHA256 = pinned hash?}
    PIN -- no --> X1b[exit 1]
    PIN -- yes --> P[parse flags]
    P -- --help / --version --> H[stderr, exit 0]
    P -- unknown --> X2[exit 2]
    P -- "hidden --dump-layout CxR" --> DL[print button rectangles, exit 0]
    P --> R{--test-random-source?}
    R -- yes --> TM[source = FILE, banner TEST MODE: NOT RANDOM]
    R -- no --> U{/dev/urandom exists?}
    U -- no --> X1c[exit 1]
    U -- yes --> L
    TM --> L["dw_load_list dw-gen.sh __WORDLIST__ (SHA256, 7776 lines)"]
    L -- fails --> X1d[exit 1]
    L --> T{stdin and stdout a terminal?}
    T -- no --> X1e[exit 1]
    T -- yes --> S["save stty; trap EXIT INT TERM HUP; raw input; alt screen, cursor off, mouse 1000+1006, focus 1004"]
    S --> D[layout for the terminal size, draw]
    D --> E["read one event (0.5 s timeout)"]
    E -- SIGWINCH seen --> D
    E -- "tap: SGR ESC [ < 0;x;y M" --> HT[hit test on the layout rectangles]
    E -- key --> K[map key to action]
    E -- focus lost --> HID[hide passphrase, draw]
    HID --> E
    HT --> ACT
    K --> ACT{action}
    ACT -- "- + 7 10 prefix sep" --> CH[change setting, forget passphrase] --> D
    ACT -- GENERATE --> GEN["dw_passphrase source N sep prefix (same core as dw-gen.sh)"] --> D
    ACT -- HIDE/SHOW, full view --> D
    ACT -- COPY / CLEAR --> CP["printf | termux-clipboard-set (stdin only)"] --> D
    ACT -- QUIT, Ctrl-C, TERM, HUP, end of input --> Q["EXIT trap: forget passphrase; mouse/focus off; clear screen + scrollback; cursor on; leave alt screen; restore stty"]
```

### Reusable core (`dw-gen.sh`)

Everything between `# BEGIN dw-gen core` and `# END dw-gen core` is
independent of the CLI. You can copy it verbatim into another bash script, such
as an installer:

```bash
dw_load_list /path/to/eff_large_wordlist.txt || { echo "$DW_ERR" >&2; exit 1; }
# or: dw_load_list "$0" __WORDLIST__   (list embedded after a marker line)
dw_passphrase /dev/urandom 7 '' '1!A' || { echo "$DW_ERR" >&2; exit 1; }
printf '%s\n' "$DW_PASSPHRASE"; DW_PASSPHRASE=
```

Or source the whole script and use its embedded list, as `dw-gen-touch.sh`
does (library mode defines the functions and runs nothing):

```bash
. /path/to/dw-gen.sh
dw_load_list /path/to/dw-gen.sh __WORDLIST__ || { echo "$DW_ERR" >&2; exit 1; }
```

Sourcing also sets `set -u` in the calling shell, like the script itself does.

The functions return 1 with a message in `DW_ERR` on error. They never exit or
print. The random source is a parameter: a device, a regular file (read with
`od -j` offsets) or a pipe such as `<(printf ...)`.

## Tests

Run all four:

```sh
bash tests/run-tests.sh                                   # Git Bash / Linux
wsl --cd / -d <distro> -- bash /mnt/c/.../dw-gen/tests/run-tests.sh
powershell.exe -NoProfile -File tests\run-tests.ps1
pwsh -NoProfile -File tests/run-tests.ps1
```

What they check:

- **Usage errors:** `--words` with `--min-entropy`, an unknown flag, `--words 0`,
  `--words 65`, a missing value, and `--prefix` with `--no-prefix` all exit 2.
- **`--help` and `--version`:** exit 0, write nothing to stdout, and help
  doesn't mention the test flag.
- **dash:** if dash is installed, running the script with it fails cleanly with
  exit 1 and a clear message.
- **Bad lists, exit 1:** a tampered `--wordlist` copy in a temp dir, a CRLF copy,
  a copy without its final newline, a missing file, and a script copy whose
  embedded list was altered.
- **Fixed byte stream:** `tests/stream.bin` (4096 bytes; see below) run with
  `--count 5 --words 7`, followed by `--count 5 --words 7 --no-prefix --separator '-'`,
  must give exactly the bytes in `tests/stream.expected`. Both scripts are held to
  that same file.
- **Stream start:** the first passphrase starts `1!Aabacuszoom`, which shows
  that the two leading rejections are skipped.
- **`--wordlist`:** using the reference copy gives the same output as the
  embedded list.
- **`--min-entropy`:** 128 gives 10 words and 91 gives 8.
- **Exhausted stream:** a stream that runs out exits 1. That covers both a long
  run over `stream.bin` and a 3-byte stream, and the 3-byte case writes nothing
  to stdout.
- **Real randomness:**
  - stdout holds exactly the passphrase lines, matching `^1!A[a-z-]+$`.
  - The `--entropy` report on stderr shows 90.47 bits.
  - The default is 7 words, with stderr empty.
  - `--words 10` gives 10 words.
  - `--self-test` passes.
- **Library mode:** sourcing `dw-gen.sh` defines the core, prints nothing and
  does not exit the caller.
- **`dw-gen-touch.sh` without a terminal:** `--help` (stderr only, hidden flags
  not mentioned), an unknown flag (exit 2), no terminal (exit 1, nothing on
  stdout), a `dw-gen.sh` with a tampered list next to it (exit 1, SHA256
  mismatch), and a `dw-gen.sh` without library mode next to it (refused before
  sourcing, so its CLI never runs).
- **Layout** (hidden `--dump-layout COLSxROWS`, the same function the UI draws
  with): at 40 x 20, with and without a fake `termux-clipboard-set`, every
  rectangle is on screen, every button is at least 3 rows tall and nothing
  overlaps; COPY, CLEAR CLIPBOARD and the warning appear only with the clipboard
  command; 39 columns is reported as too small.
- **`dw-gen-touch.sh` in a pseudo-terminal** (`script -qec`, 40 x 20, with
  `--test-random-source tests/stream.bin`). Taps are SGR mouse sequences at the
  centres of the rectangles from `--dump-layout`. A small screen model in the
  test parses everything the UI writes and fails on any byte or escape sequence
  the UI is not supposed to emit, and on any text outside the alternate screen.
  - GENERATE shows exactly the first line `dw-gen.sh` prints from the same
    stream; a second GENERATE shows the second line.
  - The test-mode banner, the empty start screen and the bits/length line.
  - HIDE removes the passphrase from the screen; SHOW brings it back.
  - Nothing but UI reaches the screen.
  - QUIT emits mouse off, cursor on and alternate screen off, leaves a blank
    screen, and the stty settings afterwards equal those before.
  - Taps on `+`, prefix and separator give the same passphrase as
    `dw-gen.sh --words 8 --no-prefix --separator -`. Keys (`0`, arrow keys,
    `-`, `s`, `p`, `g`) give the same as `--words 5 --no-prefix --separator ' '`.
    The `10` quick pick gives the same as `--words 10`, and changing a setting
    clears the shown passphrase.
  - 64 words overflow the passphrase area; tapping it shows the whole
    passphrase full-screen, equal to `dw-gen.sh --words 64`.
  - With a fake `termux-clipboard-set` that records its arguments and input,
    COPY passes exactly the passphrase on stdin with no arguments, CLEAR passes
    an empty input, and nothing is copied without a tap. The status and the
    clipboard warning are shown.
  - Ctrl-C exits 130 and restores the terminal the same way.
  - Resizing the pseudo-terminal from outside (SIGWINCH) redraws at the new
    size.

`--self-test` itself checks:

- the list's hash and count, the `ddddd<TAB>word` format, that all 7776 words are
  unique, the first and last words, and the four hyphenated words;
- the test vectors, run through the real random-source code path (bash feeds
  them through a process substitution pipe);
- the entropy arithmetic;
- a chi-square test over 77,760 real draws, 10 expected per word. With 7775
  degrees of freedom the statistic has mean 7775 and sd 125, and the pass band
  is 7150..8400 (about -5 sd to +5 sd);
- the environment report described above.

`tests/stream.bin` holds the bytes `F3 00 FF FF 00 00 F2 FF` followed by 4088
bytes from the LCG `x = (x*1103515245 + 12345) mod 2^31`, seed 20261205,
`byte = (x >> 16) & 255`. Of its 2048 byte pairs, 120 are >= 62208 and
exercise the rejection path.

### Results (2026-12-05)

| Environment | Result |
|---|---|
| WSL1 Debian 13.5 (`sentrycommander-build`), bash 5.2.37 | 50 passed, 0 failed, 0 skipped (28 for `dw-gen.sh`, 22 for library mode and `dw-gen-touch.sh`) |
| Windows PowerShell 5.1.26100.9818 | 28 passed, 0 failed |
| PowerShell 7.6.10 | 28 passed, 0 failed |
| Git Bash (MSYS2 bash 5.3.15) | 24 passed, 0 failed, 10 skipped (exit 3): this install's `od.exe` crashes with a segfault on any input, even `od --version`, so nothing that reads random bytes can run there, including all pseudo-terminal sessions of `dw-gen-touch.sh`. `dw-gen.sh` correctly refuses with exit 1 ("cannot read /dev/random"). The tests that don't need `od` pass. |

`dw-gen-touch.sh` has not been run on Android. Real Termux touch input (that a
tap arrives as an SGR click with button 0), the focus-loss hide, Termux:API
clipboard behaviour (including clearing with an empty input) and
Termux:Widget were not verified; the pseudo-terminal tests cover the same
escape sequences on Linux.

Chi-square values seen: 7674.2 and 7680.8 (bash, WSL1), 7775.8 and 7717.2
(PowerShell 5.1).

Not tested: Ubuntu, Kali, Rocky Linux 8+ and native Debian (on a real Linux
kernel), and bash 4.4 itself. No such machines or WSL instances were
available, and creating new ones was out of scope. The script uses only
features from bash 4.4 or earlier (`local -`, `mapfile`, `printf -v`,
associative arrays, `${var^^}`) and only `od` and `sha256sum` from coreutils.
Those are present in all of these distributions.

## SBOM (what this was built and tested with)

| Component | Version | Used for |
|---|---|---|
| EFF long word list | 2016-07-18 file, SHA256 `addd3553...903e` | embedded data |
| GNU bash (WSL1 Debian 13.5) | 5.2.37(1)-release (Debian package `5.2.37-2+b9`) | dw-gen.sh, tests |
| GNU coreutils `od`, `sha256sum` (WSL1 Debian) | 9.7 (package `9.7-3`) | random bytes, list hash |
| dash (WSL1 Debian) | 0.5.12-12 | shell-guard test |
| util-linux `script` (WSL1 Debian) | 2.41 | pseudo-terminal tests of dw-gen-touch.sh |
| systemd-detect-virt (WSL1 Debian) | systemd 257.13-1~deb13u1 | self-test VM report |
| Linux kernel (WSL1) | 4.4.0-26100-Microsoft | |
| GNU bash (Git Bash / MSYS2, Espressif-bundled Git) | 5.3.15(2)-release | tests without od |
| GNU coreutils `sha256sum` (Git Bash) | 8.32 | list hash (`od` from the same install crashes) |
| Windows PowerShell | 5.1.26100.9818 on .NET Framework (CLR 4.0.30319.42000) | dw-gen.ps1, tests |
| PowerShell | 7.6.10 on .NET 10.0.15 | dw-gen.ps1, tests |
| Windows | 10 IoT Enterprise LTSC 2024 (24H2), build 26100.9974, VMware VM (VMware20,1) | host |

No other dependencies. `dw-gen-touch.sh` additionally uses `stty`, and
optionally `tput` (terminal size fallback), `timeout` and
`termux-clipboard-set`. The scripts never call python, openssl, shuf or any
network service.
