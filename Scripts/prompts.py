"""Regenerate CareBoard's fixed Burmese prompts from the local, verified Htet Myat pack on macOS."""
import argparse
import hashlib
import json
import subprocess
import tempfile
import wave
from pathlib import Path
from zipfile import ZipFile

import numpy as np
ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'Resources'


def session(path):
    import onnxruntime as ort
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = 4
    opts.inter_op_num_threads = 1
    opts.log_severity_level = 3
    opts.enable_mem_pattern = False
    return ort.InferenceSession(str(path), opts, providers=["CPUExecutionProvider"])


def windowed_audio(decoder, inputs):
    """Keep the full timing prediction. Blend adjacent decodes inside their overlap."""
    frames = inputs["prosody"].shape[2]
    step, context, hop = 88, 10, 600  # Nara Mini v1 yields 600 samples per 25 ms frame.
    fade = 240
    ramp = np.linspace(0, 1, 2 * fade, dtype=np.float32)
    result = np.empty(frames * hop, dtype=np.float32)
    for pos in range(0, frames, step):
        end = min(frames, pos + step)
        left, right = max(0, pos - context), min(frames, end + context)
        chunk = {k: v if k == "style" else v[:, :, left:right] for k, v in inputs.items()}
        audio = decoder.run(None, chunk)[0].ravel()
        if audio.size != (right - left) * hop:
            raise ValueError("Unexpected Nara hop size")
        start = pos * hop
        stop = end * hop + (fade if end < frames else 0)
        if pos:
            overlap = slice(start - fade, start + fade)
            offset = start - left * hop
            result[overlap] *= 1 - ramp
            result[overlap] += ramp * audio[offset-fade:offset+fade]
            start += fade
        result[start:stop] = audio[start-left*hop:stop-left*hop]
    return result


def generate(tmp, pack, missing_only):
    catalog = json.loads((ASSETS / 'voices/catalog.json').read_text())
    expected = next(entry['sha256'] for entry in catalog if entry['id'] == 'htet-myat')
    if hashlib.sha256(pack.read_bytes()).hexdigest() != expected:
        raise ValueError('Voice checksum mismatch')
    with ZipFile(pack) as archive:
        archive.extractall(tmp)
    metadata = json.loads((tmp / 'voice.json').read_text())
    encoder, decoder = [session(tmp / f'{name}.onnx') for name in ('encoder', 'decoder')]
    swift = (ROOT / 'Core/MSay.swift').read_text() + (ROOT / 'Core/MSayGrammar.swift').read_text() + '\nSayPage.phrases.forEach { print($0) }\n'
    (tmp / 'phrases.swift').write_text(swift)
    texts = subprocess.check_output(['swift', str(tmp / 'phrases.swift')], text=True).splitlines()
    script = (ASSETS / 'nara/frontend.js').read_text() + """
const fs = require('fs');
const englishTable = require('vm').runInNewContext(fs.readFileSync('pack/english.js','utf8')+';englishTable');
const convert = burmeseFrontend(JSON.parse(fs.readFileSync('pack/rules.json','utf8')));
console.log(JSON.stringify(process.argv.slice(1).map(s => readingPhrases(s, convert))));
"""
    prompts = json.loads(subprocess.check_output(['node', '-e', script, *texts], cwd=ASSETS / 'nara'))
    dest = ROOT / 'App/MSayAudio'
    dest.mkdir(exist_ok=True)
    for text, phrases in zip(texts, prompts, strict=True):
        name = hashlib.sha256(text.encode()).hexdigest() + '.m4a'
        if missing_only and (dest / name).is_file():
            continue
        audio = []
        for phrase in phrases:
            ids = [metadata['vocab'][c] for c in ' '.join(phrase['symbols'])]
            index = np.argmin(np.abs(np.array(metadata['centers']) - len(ids)))
            style = np.array([metadata['styles'][index]], dtype=np.float32)
            durations, prosody, tokens = encoder.run(['durations', 'prosody', 'text'], {
                'style': style, 'tokens': np.array([[0, *ids, 0]], dtype=np.int64)})
            inputs = {k: np.repeat(v, durations[0], axis=2) for k, v in (('prosody', prosody), ('text', tokens))}
            audio.append(windowed_audio(decoder, dict(inputs, style=style)))
        pcm = np.concatenate(audio)
        peak = np.abs(pcm).max()
        if not np.isfinite(peak) or peak < 0.0001 or len(pcm) < 4800:
            raise ValueError(text)
        path = tmp / 'clip.wav'
        with wave.open(str(path), 'wb') as clip:
            clip.setparams((1, 2, 24000, 0, 'NONE', 'not compressed'))
            clip.writeframes((pcm * (28000 / peak)).astype('<i2').tobytes())
        subprocess.run(['afconvert', '-f', 'm4af', '-d', 'aac', '-b', '48000', str(path), str(tmp / name)], check=True)
        (tmp / name).replace(dest / name)
        print(text, len(pcm) / 24000, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pack', type=Path, help='Path to nara-htet-myat-mixed.zip')
    parser.add_argument('--missing-only', action='store_true', help='Keep existing exact-text clips')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        generate(Path(directory), args.pack, args.missing_only)
