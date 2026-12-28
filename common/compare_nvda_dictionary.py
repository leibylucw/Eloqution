#!/usr/bin/env python3
"""Compare nvda_speech.c with NVDA's own dictionary code on random entries.

Pass a shared library built from nvda_dictionary.c, nvda_speech.c and PCRE2,
and NVDA's source/speechDictHandler/types.py. Needs the `regex` package, as
NVDA does. On Windows link the library with a .def file. Known differences:
NVDA folds the German sharp s and ligatures to several letters; PCRE2 does not.
"""
import ctypes
import enum
import importlib.util
import random
import sys
import tempfile
import types
from pathlib import Path

SIZE, POINTER = ctypes.c_size_t, ctypes.c_void_p


def nvda_dictionary(path):
    """NVDA's class, with stand-ins for the parts that need NVDA running."""
    quiet = types.SimpleNamespace(**dict.fromkeys(
        ("debug", "debugWarning", "warning", "exception", "error", "info"), lambda *_args, **_kw: None))
    for name, values in {
            "config": {"conf": {"featureFlag": {"speechDictsUseModernRegex": True}}},
            "globalVars": {}, "api": {}, "synthDriverHandler": {"SynthDriver": object},
            "logHandler": {"log": quiet},
            "NVDAState": {"WritePaths": types.SimpleNamespace(), "shouldWriteToDisk": lambda: False},
            "utils": {}, "utils.displayString": {
                "DisplayStringIntEnum": enum.IntEnum, "DisplayStringStrEnum": enum.StrEnum},
            "speechDictHandler": {"__path__": []}, "speechDictHandler.dictFormatUpgrade": {}}.items():
        sys.modules[name] = types.ModuleType(name)
        sys.modules[name].__dict__.update(values)
    sys.modules["speechDictHandler"].dictFormatUpgrade = sys.modules["speechDictHandler.dictFormatUpgrade"]
    spec = importlib.util.spec_from_file_location("speechDictHandler.types", path)
    module = sys.modules[spec.name] = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.SpeechDict


def main():
    library = ctypes.CDLL(str(Path(sys.argv[1]).resolve()))
    dictionary_class = nvda_dictionary(sys.argv[2])
    library.reloq_nvda_speech_new.restype = POINTER
    library.reloq_nvda_speech_free.argtypes = [POINTER]
    library.reloq_nvda_speech_add.argtypes = [POINTER, ctypes.c_char_p, SIZE]
    library.reloq_nvda_speech_apply.argtypes = [
        POINTER, ctypes.c_char_p, SIZE, ctypes.POINTER(POINTER), ctypes.POINTER(SIZE),
        ctypes.POINTER(POINTER), ctypes.POINTER(ctypes.c_int)]

    def apply(handle, text):
        # The small results are left to the end of this process.
        data, out, size, offsets, matched = text.encode(), POINTER(), SIZE(), POINTER(), ctypes.c_int()
        assert library.reloq_nvda_speech_apply(handle, data, len(data), out, size, offsets, matched)
        return ctypes.string_at(out.value, size.value).decode()

    rng, cases = random.Random(20261227), 0
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder, "test.dic")
        for alphabet in ("aAbBsSiIeE12 _-'.", "aAéÉçÇñöÖüÜøØåžЖжσς 1-'"):
            for _ in range(4000):
                data = "".join("{}\t{}\t{}\t{}\n".format(
                    "".join(rng.choices(alphabet, k=rng.randint(1, 3))),
                    "".join(rng.choices("abc \\$", k=rng.randint(0, 3))),
                    rng.randint(0, 1), rng.choice((0, 2, 3, 4, 5))) for _ in range(rng.randint(1, 3))).encode()
                path.write_bytes(data)
                expected, handle = dictionary_class(), library.reloq_nvda_speech_new()
                expected.load(str(path))
                assert library.reloq_nvda_speech_add(handle, data, len(data)), data
                for _ in range(5):
                    text = "".join(rng.choices(alphabet, k=rng.randint(1, 20)))
                    assert apply(handle, text) == expected.sub(text), (data.decode(), text)
                    cases += 1
                library.reloq_nvda_speech_free(handle)
    print(f"NVDA's dictionary code and nvda_speech.c agree on {cases} random cases")


if __name__ == "__main__":
    main()
