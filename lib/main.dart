import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'wav_reverser.dart';

void main() => runApp(const VoiceReverseApp());

class VoiceReverseApp extends StatelessWidget {
  const VoiceReverseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Reverse Voice',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.deepPurple,
      ),
      home: const HomePage(),
    );
  }
}

enum Playing { none, original, reversed }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();

  bool _isRecording = false;
  bool _busy = false;
  Playing _playing = Playing.none;
  String? _originalPath;
  String? _reversedPath;
  Duration _elapsed = Duration.zero;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = Playing.none);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggleRecord() async {
    if (_isRecording) {
      await _stopRecording();
    } else {
      await _startRecording();
    }
  }

  Future<void> _startRecording() async {
    if (!await _recorder.hasPermission()) {
      _snack('Microphone permission is needed to record.');
      return;
    }
    await _player.stop();
    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/original.wav';

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 44100,
        numChannels: 1,
      ),
      path: path,
    );

    _elapsed = Duration.zero;
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      setState(() => _elapsed += const Duration(milliseconds: 100));
    });
    setState(() {
      _isRecording = true;
      _playing = Playing.none;
      _originalPath = null;
      _reversedPath = null;
    });
  }

  Future<void> _stopRecording() async {
    _timer?.cancel();
    final path = await _recorder.stop();
    setState(() {
      _isRecording = false;
      _busy = true;
    });

    try {
      if (path == null) throw Exception('Nothing was recorded');
      final dir = await getApplicationDocumentsDirectory();
      final reversed =
          await WavReverser.reverse(path, '${dir.path}/reversed.wav');
      setState(() {
        _originalPath = path;
        _reversedPath = reversed.path;
      });
      await _play(Playing.reversed); // play it backwards right away
    } catch (e) {
      _snack('Could not reverse the recording: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _play(Playing which) async {
    if (_playing == which) {
      await _player.stop();
      setState(() => _playing = Playing.none);
      return;
    }
    final path = which == Playing.original ? _originalPath : _reversedPath;
    if (path == null || !File(path).existsSync()) return;
    await _player.stop();
    await _player.play(DeviceFileSource(path));
    setState(() => _playing = which);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final t = (d.inMilliseconds.remainder(1000) ~/ 100).toString();
    return '$m:$s.$t';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasAudio = _reversedPath != null && !_busy && !_isRecording;

    return Scaffold(
      appBar: AppBar(title: const Text('Reverse Voice'), centerTitle: true),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              Text(
                _isRecording
                    ? 'Recording…'
                    : _busy
                        ? 'Reversing…'
                        : hasAudio
                            ? 'Tap a button to listen'
                            : 'Tap the mic and say something',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text(
                _fmt(_elapsed),
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              const SizedBox(height: 40),
              GestureDetector(
                onTap: _busy ? null : _toggleRecord,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: _isRecording ? 150 : 130,
                  height: _isRecording ? 150 : 130,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isRecording ? Colors.redAccent : scheme.primary,
                    boxShadow: [
                      BoxShadow(
                        color: (_isRecording ? Colors.redAccent : scheme.primary)
                            .withValues(alpha: 0.5),
                        blurRadius: _isRecording ? 40 : 20,
                        spreadRadius: _isRecording ? 8 : 2,
                      ),
                    ],
                  ),
                  child: _busy
                      ? const Padding(
                          padding: EdgeInsets.all(45),
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : Icon(
                          _isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                          size: 64,
                          color: Colors.white,
                        ),
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: _PlayButton(
                      label: 'Original',
                      icon: Icons.play_arrow_rounded,
                      active: _playing == Playing.original,
                      onPressed: hasAudio ? () => _play(Playing.original) : null,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _PlayButton(
                      label: 'Reversed',
                      icon: Icons.replay_rounded,
                      active: _playing == Playing.reversed,
                      onPressed: hasAudio ? () => _play(Playing.reversed) : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 18),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      onPressed: onPressed,
      icon: Icon(active ? Icons.stop_rounded : icon),
      label: Text(active ? 'Stop' : label),
    );
  }
}
