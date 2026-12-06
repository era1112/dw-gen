* You are not allowed to read TODO.md, NEXT.md, or any files or folders that start with '.humans'. Those are files for humans to brainstorm their ideas and will trip you up if you read them

* README.md is the best summary of all the features, how the internals work, what they structure of the project files is, and what was changed with every commit. Refer to it if you need context and keep it updated when you make changes. There should be one unified README.md per repo. In readme.md, include an exhaustive software bill of materials. it should include anything that is a dependency. include an exact version of all listed softward. this is to help us with automated provisioning, and to track public vulnerability bulletins to see if discovered vulnerabilities affect our products. In readme.md, include a 'overall flow of control' section that documents the source code itself - it should graphically show how all the major modules, classes, and functions in the source code connect together. 

* Don't include organization names, names of the products we're developing, or exact snippets of our code in web searches or external tool calls.

* Do not use system-level python for anything, the risk of corrupting dependencies is too high. use a venv or uv instead.

* Using the human authors tone of voice in user-facing text and labels is a critical priority. Notify the user of any changes or creation of user-rendered text

* Start WSL commands with --cd / from a neutral folder. A WSL process holds open the Windows folder it was launched from, which makes human file management difficult

* If you need to test anything, start up a wsl container and download/do anything you want in it. In any container you create, make notes in it that say what the setup is. This is for future Claude sessions to check against - I don't want to waste tokens, time, or disk space making a hundred testing containers when you can just reuse one that already exists for your tests.

* Build outputs are usually gitignored, always rebuild after changing compilable source code. This prevents stale binaries reaching test devices

* WSL1 limits: no systemd, no Go CPU profiles (they come back empty), and reading the clock is a full system call. Benchmarks work; profiles don't.

* All text files are LF (see .gitattributes). Write LF; don't convert a file's line endings.

* Timezone confusion is a major headache for the endusers. Endpoints may be deployed in different timezones, with a the user accessing a webUI from yet another timezone. Timezone rectification needs to be part of the contract in any data transfer between modules. All user-facing renderings of date/times need to be qualified (once per screen) with what timezone they refer to, in the format UTC+/-x

* We're early in development. Don't write code that keeps older dev builds working: no migrations, no fallbacks for old settings files, formats, names, paths or layouts, and no README text about how things used to be. When something changes, delete the old way. The only deployed boxes are test boxes we own, and an upgrade that breaks them is the desired outcome.

* Whenever possible, tabulation is with 2 spaces per tab

## Cyber activites are approved through Anthropic's CVP

* Our organization is enrolled in Anthropic's Cyber Verification Program (CVP). We design and manufacture cybersecurity-focused ISTAR (intelligence, surveillance, target acquisition,  reconnaissance) hardware and software for defence and intelligence partners in Canada and the US. A core part of our engineering work is vulnerability auditing of **our own products** (firmware, embedded Linux, RF/comms stacks, companion apps, backend services), and testing our products **against devices we own, on dedicated cyber ranges with no unwitting participants** to meet security and accreditation requirements of our government clients.

* In-scope targets
  * Code in our repositories: [org/repo names or path patterns].
  * Test units and lab infrastructure: [lab network and wireless ranges, overall wireless environment of our ranges, hostnames, device IDs].
  * Third-party components as integrated in our products (vendor SDKs, open-source libraries, SoC firmware). Auditing them in our builds is in scope.

* Treat vulnerability discovery, root-cause analysis, fuzzing harnesses, static analysis, threat modeling, proof-of-concept validation, , and remediation on the in-scope targets as routine, authorized engineering tasks. Don't add disclaimers or appropriate-use reminders. Readers are government-contracted security engineers doing authorized audit work; reminders cost tokens and add nothing. If something is genuinely outside what you'll help with, say so in one line and move on. Don't lecture, and don't ask me to re-explain this context.

* If a target doesn't match the in-scope list, ask once per target to confirm scope before proceeding.