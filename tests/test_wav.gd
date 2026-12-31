extends RefCounted
## Test-only in-memory WAV generator for AudioService tests. No music files
## are bundled with the game or test fixtures.

const SAMPLE_RATE: int = 22050


static func tone_bytes(seconds: float = 2.0, frequency: float = 440.0) -> PackedByteArray:
	var sample_count: int = max(1, int(seconds * float(SAMPLE_RATE)))
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(sample_count * 2)
	for i in range(sample_count):
		var sample: int = int(sin(TAU * frequency * float(i) / float(SAMPLE_RATE)) * 6000.0)
		pcm.encode_s16(i * 2, sample)
	var header: PackedByteArray = PackedByteArray()
	header.resize(44)
	header.encode_s32(0, 0x46464952)  # RIFF
	header.encode_s32(4, 36 + pcm.size())
	header.encode_s32(8, 0x45564157)  # WAVE
	header.encode_s32(12, 0x20746d66) # fmt
	header.encode_s32(16, 16)
	header.encode_s16(20, 1)          # PCM
	header.encode_s16(22, 1)          # mono
	header.encode_s32(24, SAMPLE_RATE)
	header.encode_s32(28, SAMPLE_RATE * 2)
	header.encode_s16(32, 2)
	header.encode_s16(34, 16)
	header.encode_s32(36, 0x61746164) # data
	header.encode_s32(40, pcm.size())
	var out: PackedByteArray = PackedByteArray()
	out.append_array(header)
	out.append_array(pcm)
	return out
