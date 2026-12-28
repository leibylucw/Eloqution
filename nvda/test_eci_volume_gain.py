"""Output gain keeps timing and index positions, and never clips."""
import argparse, struct
from pathlib import Path
from _reloq_eci_direct import (DirectEciEngine, EciIndex, GENDER, NATIVE_SPEED, PAUSE_MODE, SAMPLE_RATE,
                               SAMPLE_RATES, VOLUME_GAIN)

CEILING = 29203  # -1 dBFS
PARTS = [EciIndex(1), "Hello, this is a test. ", EciIndex(2), "Another sentence follows, ", EciIndex(3),
         "with the last mark.", EciIndex(4)]


def render(engine):
    pcm, marks = bytearray(), []
    assert engine.speak(PARTS, pcm.extend, lambda value: marks.append((value, len(pcm) // 2)))
    return struct.unpack(f"<{len(pcm) // 2}h", pcm), marks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, required=True)
    library = parser.parse_args().library
    cases = 0
    for dialect in (0x10000, 0x40000, 0x80000):
        engine = DirectEciEngine(library, native_voice=True, dialect=dialect, encoding="utf-8")
        try:
            assert engine._dll.eciGetParam(engine._handle, VOLUME_GAIN) == 0
            for invalid in (-1, 13):
                assert engine._dll.eciSetParam(engine._handle, VOLUME_GAIN, invalid) == -1
            for rate in SAMPLE_RATES:
                for speed, pause in ((50, 0), (150, 2), (250, 2)):
                    for gender in (0, 1):
                        for parameter, value in ((SAMPLE_RATE, rate), (NATIVE_SPEED, speed),
                                                 (PAUSE_MODE, pause), (GENDER, gender), (VOLUME_GAIN, 0)):
                            engine.set_parameter(parameter, value)
                        plain, marks = render(engine)
                        level = sum(map(abs, plain))
                        assert [value for value, _ in marks] == [1, 2, 3, 4]
                        for gain in (3, 6, 9, 12):
                            engine.set_parameter(VOLUME_GAIN, gain)
                            loud, loud_marks = render(engine)
                            assert len(loud) == len(plain) and loud_marks == marks, (dialect, rate, speed, gain)
                            assert max(map(abs, loud)) <= CEILING
                            louder = sum(map(abs, loud))
                            assert louder > level, (dialect, rate, speed, gain)
                            level = louder
                            cases += 1
                        engine.set_parameter(VOLUME_GAIN, 0)
                        assert render(engine) == (plain, marks), "gain off must restore the original PCM"
        finally:
            engine.close()
    print(f"volume gain: {cases} cases keep sample counts and index positions, without clipping")


if __name__ == "__main__":
    main()
