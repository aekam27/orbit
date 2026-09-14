import array, math, random, sys, wave
from pathlib import Path

root = Path(__file__).resolve().parents[1]
out = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "work/generated/Audio"
out.mkdir(parents=True, exist_ok=True)
rate = 22050
random.seed(7349)
for name in ['brown', 'rain', 'ocean']:
    frames = array.array('h')
    low = mid = 0.0
    for i in range(rate * 60):
        t = i / rate
        white = random.uniform(-1, 1)
        low = 0.985 * low + 0.015 * white
        mid = 0.80 * mid + 0.20 * white
        if name == 'brown':
            value = low * 1.9
        elif name == 'rain':
            value = (mid * 0.63 + white * 0.095) * (0.9 + 0.1 * math.sin(2 * math.pi * t / 15))
        else:
            swell = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(2 * math.pi * t / 12)) ** 2
            value = (low * 1.6 + mid * 0.25) * swell
        envelope = min(1.0, t / 0.05, (60 - t) / 0.05)
        frames.append(int(max(-0.85, min(0.85, value * envelope)) * 32767))
    with wave.open(str(out / f'{name}.wav'), 'wb') as f:
        f.setnchannels(1); f.setsampwidth(2); f.setframerate(rate); f.writeframes(frames.tobytes())
    print(name, len(frames) / rate, 'seconds', 'peak', max(abs(x) for x in frames) / 32767)
frames = array.array('h')
for i in range(rate * 3):
    t = i / rate
    fade = min(1, t / 0.03) * math.exp(-t * 2.4)
    value = (math.sin(2 * math.pi * 523.25 * t) + 0.35 * math.sin(2 * math.pi * 784.88 * t)) * fade * 0.14
    frames.append(int(value * 32767))
with wave.open(str(out / 'chime.wav'), 'wb') as f:
    f.setnchannels(1); f.setsampwidth(2); f.setframerate(rate); f.writeframes(frames.tobytes())
