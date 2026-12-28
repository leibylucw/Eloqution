# NVDA add-on

This folder builds **Eloqution** for NVDA 2026.1 or later in a 64-bit Windows
process, and for Linda on Linux. It is based on the ReLoq C add-on, but has its
own identity, so both can be installed. See the
[release notes](../docs/releases/eloqution-1.0.0.md) and the add-on's built-in help.

Install the `.nvda-addon` file, restart NVDA and choose **Eloqution** with
NVDA+Control+S.

## Build and validate

A Windows x64 build of the ECI DLL and GNU gettext's `msgfmt` are required.

```sh
make -C eci windows-x64
python3 addon/build_synth.py
python3 -B addon/test_synth.py
```

The output is `dist/eloqution-synth-x64-1.0.0.nvda-addon`. The build and
host tests do not replace a listening test in NVDA on Windows. English and
German UI translations are maintained in `synth/locale/`; see
[TRANSLATING.md](TRANSLATING.md) for translation guidance.
