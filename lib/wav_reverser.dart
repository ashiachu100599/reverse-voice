import 'dart:io';
import 'dart:typed_data';

/// Reads a PCM WAV file, reverses its audio frames, and writes a new WAV file.
class WavReverser {
  static Future<File> reverse(String inputPath, String outputPath) async {
    final bytes = await File(inputPath).readAsBytes();
    final data = ByteData.sublistView(bytes);

    if (bytes.length < 12 ||
        String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw const FormatException('Not a WAV file');
    }

    int numChannels = 1;
    int sampleRate = 44100;
    int bitsPerSample = 16;
    int? dataOffset;
    int? dataSize;

    // Walk the chunks instead of assuming a fixed 44-byte header.
    int pos = 12;
    while (pos + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
      int size = data.getUint32(pos + 4, Endian.little);
      final body = pos + 8;

      if (id == 'fmt ') {
        numChannels = data.getUint16(body + 2, Endian.little);
        sampleRate = data.getUint32(body + 4, Endian.little);
        bitsPerSample = data.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        dataOffset = body;
        // Some recorders leave the size as 0 or too big; clamp to the file.
        if (size == 0 || body + size > bytes.length) {
          size = bytes.length - body;
        }
        dataSize = size;
        break;
      }
      pos = body + size + (size.isOdd ? 1 : 0);
    }

    if (dataOffset == null || dataSize == null) {
      throw const FormatException('No audio data found');
    }

    final frameSize = numChannels * (bitsPerSample ~/ 8);
    final frameCount = dataSize ~/ frameSize;
    final pcm = Uint8List(frameCount * frameSize);

    // Copy frames back to front (keeps each sample's bytes in order).
    for (int i = 0; i < frameCount; i++) {
      final src = dataOffset + (frameCount - 1 - i) * frameSize;
      pcm.setRange(i * frameSize, (i + 1) * frameSize, bytes, src);
    }

    final out = BytesBuilder()
      ..add(_header(pcm.length, sampleRate, numChannels, bitsPerSample))
      ..add(pcm);
    return File(outputPath).writeAsBytes(out.toBytes(), flush: true);
  }

  static Uint8List _header(
      int dataLen, int sampleRate, int channels, int bits) {
    final h = ByteData(44);
    void str(int o, String s) {
      for (int i = 0; i < 4; i++) {
        h.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    final byteRate = sampleRate * channels * bits ~/ 8;
    str(0, 'RIFF');
    h.setUint32(4, 36 + dataLen, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little); // PCM
    h.setUint16(22, channels, Endian.little);
    h.setUint32(24, sampleRate, Endian.little);
    h.setUint32(28, byteRate, Endian.little);
    h.setUint16(32, channels * bits ~/ 8, Endian.little);
    h.setUint16(34, bits, Endian.little);
    str(36, 'data');
    h.setUint32(40, dataLen, Endian.little);
    return h.buffer.asUint8List();
  }
}
