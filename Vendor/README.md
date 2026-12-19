# Vendor

`libchdr` is [rtissera/libchdr](https://github.com/rtissera/libchdr) v0.3.0 (93d8c23), unchanged, without its tests, CMake
files and `deps/lzma-25.01/Asm`. The one file added is `include/module.modulemap`, for Swift. SwiftPM builds `unity.c`,
which includes the rest. To update: copy the same folders from the new tag, keep the module map, and bring
`Third-Party Licenses.txt` up to date (the app carries it).
