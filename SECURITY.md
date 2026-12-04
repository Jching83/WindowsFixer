# Security policy

WindowsFixer runs with administrator rights and changes system settings, so security reports are taken seriously.

## Reporting a vulnerability

Please **don't open a public issue** for security problems. Report them privately instead:

1. Go to the [**Security** tab](https://github.com/Jching83/WindowsFixer/security) of this repository.
2. Click **Report a vulnerability**.
3. Describe the problem, how to reproduce it, and which version you used. The sidebar shows the version, for
   example "WindowsFixer v1.0.0".

You'll get a reply as soon as possible. Once a fix is released, the report can be published with credit to you,
if you'd like.

## What counts

Examples of what to report:

- A way to make WindowsFixer run code or change settings that the user didn't choose.
- A change that leaves Windows broken, or that WindowsFixer can't undo, when the app says it can.
- Cleanup deleting files outside the folders it lists.
- A release ZIP whose contents don't match the source code, or whose checksum doesn't match the release notes.

Ordinary bugs and tweak requests are welcome as normal [issues](https://github.com/Jching83/WindowsFixer/issues).

## Supported versions

Only the [latest release](https://github.com/Jching83/WindowsFixer/releases/latest) gets fixes.

## Verifying a download

Each release lists the SHA-256 checksum of its ZIP. Check your download in PowerShell with
`Get-FileHash .\WindowsFixer-vX.Y.Z.zip` and compare the two. Release tags are protected, so a published
version always points at the same code.
