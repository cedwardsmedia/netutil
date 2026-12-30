# finger

The `.c` and `.h` files in this folder are from Apple's `adv_cmds` at tag `adv_cmds-237`
(<https://github.com/apple-oss-distributions/adv_cmds/tree/adv_cmds-237/finger>).

The code is BSD-licensed; the terms are at the top of each file.
`Scripts/build-tools.sh` compiles it for each Mac architecture. To update it,
replace these files with the ones from a newer tag. `compat/utmp.h` is ours and
stands in for a deprecated system header.
