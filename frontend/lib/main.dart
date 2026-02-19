import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'package:crypto/crypto.dart';

late List<CameraDescription> _cameras;

const String backendBaseUrl = 'http://localhost:8000';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    _cameras = await availableCameras();
  } catch (e) {
    _cameras = [];
  }
  runApp(const VeritasAIApp());
}

class VeritasAIApp extends StatelessWidget {
  const VeritasAIApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Veritas AI',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        colorScheme: const ColorScheme.dark(
          primary: Colors.cyanAccent,
          secondary: Colors.redAccent,
          surface: Color(0xFF1E293B),
        ),
        useMaterial3: true,
      ),
      home: const MentalistDashboard(),
    );
  }
}

class MentalistDashboard extends StatefulWidget {
  const MentalistDashboard({super.key});

  @override
  State<MentalistDashboard> createState() => _MentalistDashboardState();
}

class _MentalistDashboardState extends State<MentalistDashboard> with TickerProviderStateMixin {
  CameraController? _cameraController;
  final AudioRecorder _audioRecorder = AudioRecord();
  final AudioPlayer _audioPlayer = AudioPlayer();
  
  bool _isRecording = false;
  bool _isLoading = false;
  bool _isStressSpike = false;
  String _statusMessage = "";
  String _subjectId = "UNIDENTIFIED";
  Map<String, dynamic>? _result;
  
  // Real-time wave and tracking data
  List<double> _liveWave = List.filled(30, 0.1);
  List<List<double>> _spectrogramData = List.generate(40, (_) => List.filled(10, 0.0));
  Offset _targetPosition = const Offset(0.5, 0.4); // Normalized 0.0 - 1.0
  Timer? _waveTimer;

  late AnimationController _scanController;

  @override
  void initState() {
    super.initState();
    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();

    if (_cameras.isNotEmpty) {
      _cameraController = CameraController(_cameras[0], ResolutionPreset.medium);
      _cameraController!.initialize().then((_) {
        if (!mounted) return;
        setState(() {});
      });
    }
  }

  String _generateForensicId() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rand = math.Random();
    String code = String.fromCharCodes(Iterable.generate(3, (_) => chars.codeUnitAt(rand.nextInt(chars.length))));
    int num = rand.nextInt(900) + 100;
    String suffix = String.fromCharCodes(Iterable.generate(2, (_) => chars.codeUnitAt(rand.nextInt(chars.length))));
    return "VER-$code-$num-$suffix";
  }

  void _startLiveFeedback() {
    _waveTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      setState(() {
        _liveWave.removeAt(0);
        double newVal = math.Random().nextDouble() * 0.8 + 0.1;
        _liveWave.add(newVal);
        
        // Update Spectrogram
        _spectrogramData.removeAt(0);
        _spectrogramData.add(List.generate(10, (index) => math.Random().nextDouble() * (index / 10 + 0.2) * (newVal)));

        // Detect stress spike (intensity > 0.75)
        _isStressSpike = _isRecording && newVal > 0.75;

        // Subtle random movement for target crosshair
        if (_isRecording) {
          _targetPosition = Offset(
            (0.5 + (math.Random().nextDouble() - 0.5) * 0.1).clamp(0.2, 0.8),
            (0.4 + (math.Random().nextDouble() - 0.5) * 0.1).clamp(0.2, 0.7),
          );
        }
      });
    });
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      // STOP
      final path = await _audioRecorder.stop();
      _waveTimer?.cancel();
      setState(() {
        _isRecording = false;
        _isLoading = true;
        _isStressSpike = false;
        _statusMessage = "Analyzing Speech Patterns...";
        _targetPosition = const Offset(0.5, 0.4); // Reset position
      });
      
      if (path != null) {
        _uploadAndAnalyze(path);
      }
    } else {
      // START
      if (await _audioRecorder.hasPermission()) {
        final directory = await getTemporaryDirectory();
        final path = '${directory.path}/audit_${DateTime.now().millisecondsSinceEpoch}.m4a';
        
        await _audioRecorder.start(const RecordConfig(), path: path);
        _startLiveFeedback();
        setState(() {
          _isRecording = true;
          _subjectId = _generateForensicId();
          _result = null;
        });
      }
    }
  }

  Future<void> _saveEvidenceAutomatically(Map<String, dynamic> data) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final path = '${directory.path}/veritas_evidence_log.jsonl';
      final file = File(path);

      final entryData = {
        "subject_id": _subjectId,
        "timestamp": DateTime.now().toIso8601String(),
        "summary": data['summary'],
        "temporal_analysis": data['temporal_analysis'],
        "linguistic_markers": data['linguistic_markers'],
      };

      final dataString = json.encode(entryData);
      final bytes = utf8.encode(dataString + _subjectId);
      final hash = sha256.convert(bytes).toString();

      final jsonlEntry = json.encode({
        "data": entryData,
        "notary_hash": hash,
      });

      await file.writeAsString('$jsonlEntry\n', mode: FileMode.append);
      print("Evidence automatically logged to: $path");
    } catch (e) {
      print("Error saving evidence: $e");
    }
  }

  Future<void> _uploadAndAnalyze(String filePath) async {
    try {
      var uri = Uri.parse('$backendBaseUrl/analyze');
      var request = http.MultipartRequest('POST', uri);
      request.files.add(await http.MultipartFile.fromPath('file', filePath));
      request.fields['style'] = "modern";

      var response = await request.send();
      if (response.statusCode == 200) {
        var responseData = await response.stream.bytesToString();
        final decoded = json.decode(responseData);
        setState(() {
          _result = decoded;
          _isLoading = false;
        });
        
        // AUTOMATIC LOGGING
        _saveEvidenceAutomatically(decoded);
        
        _playRevelation(decoded['revelation_audio_url']);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      print("Error: $e");
    }
  }

  Future<void> _playRevelation(String? relativeUrl) async {
    if (relativeUrl == null) return;
    final fullUrl = '$backendBaseUrl${relativeUrl.startsWith('/') ? '' : '/'}$relativeUrl';
    await _audioPlayer.play(UrlSource(fullUrl));
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _waveTimer?.cancel();
    _scanController.dispose();
    super.dispose();
  }

  Future<void> _verifyLogIntegrity() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final path = '${directory.path}/veritas_evidence_log.jsonl';
      final file = File(path);
      
      if (!await file.exists()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("No evidence logs found to verify.")),
        );
        return;
      }

      final lines = await file.readAsLines();
      
      int validCount = 0;
      int tamperedCount = 0;

      for (var line in lines) {
        if (line.trim().isEmpty) continue;
        try {
          final entry = json.decode(line);
          final entryData = entry['data'];
          final storedHash = entry['notary_hash'];
          final subjectId = entryData['subject_id'];
          
          final dataString = json.encode(entryData);
          final bytes = utf8.encode(dataString + subjectId);
          final calculatedHash = sha256.convert(bytes).toString();
          
          if (storedHash == calculatedHash) {
            validCount++;
          } else {
            tamperedCount++;
          }
        } catch (e) {
          tamperedCount++; // Line is corrupt or manually altered
        }
      }

      _showIntegrityDialog(validCount, tamperedCount);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: Colors.red, content: Text("Verification Error: $e")),
      );
    }
  }

  void _showIntegrityDialog(int valid, int tampered) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: Row(
          children: [
            Icon(tampered > 0 ? Icons.gpp_bad : Icons.verified_user, 
                 color: tampered > 0 ? Colors.redAccent : Colors.greenAccent),
            const SizedBox(width: 10),
            const Text("INTEGRITY AUDIT"),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Verified Entries: $valid", style: const TextStyle(color: Colors.greenAccent)),
            const SizedBox(height: 8),
            Text("Tampered/Corrupt: $tampered", 
                 style: TextStyle(color: tampered > 0 ? Colors.redAccent : Colors.grey)),
            if (tampered > 0) ...[
              const SizedBox(height: 16),
              const Text("WARNING: Unauthorized modifications detected in the evidence ledger.", 
                         style: TextStyle(fontSize: 12, color: Colors.redAccent, fontWeight: FontWeight.bold)),
            ] else ...[
              const SizedBox(height: 16),
              const Text("All cryptographic signatures matched. Ledger is secure.", 
                         style: TextStyle(fontSize: 12, color: Colors.white70)),
            ]
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("CLOSE")),
        ],
      ),
    );
  }

  Future<void> _purgeDatabase() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final path = '${directory.path}/veritas_evidence_log.jsonl';
      final file = File(path);
      
      if (await file.exists()) {
        await file.delete();
      }
      
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.orangeAccent,
          content: Text("DATABASE PURGED: All evidence logs have been destroyed."),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: Colors.red, content: Text("Purge Error: $e")),
      );
    }
  }

  void _showPurgeConfirmation() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(side: const BorderSide(color: Colors.redAccent, width: 1), borderRadius: BorderRadius.circular(12)),
        title: const Row(
          children: [
            Icon(Icons.terminal, color: Colors.redAccent),
            const SizedBox(width: 10),
            const Text("ROOT ACCESS REQUIRED", style: TextStyle(fontFamily: 'monospace', fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("Initiating total evidence wipe. This action is irreversible.", 
                       style: TextStyle(color: Colors.white70, fontSize: 14)),
            const SizedBox(height: 30),
            GestureDetector(
              onLongPress: () {
                Navigator.pop(context);
                _purgeDatabase();
              },
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.redAccent.withOpacity(0.5)),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.fingerprint, size: 50, color: Colors.redAccent),
                    SizedBox(height: 8),
                    const Text("HOLD TO PURGE", style: TextStyle(fontSize: 8, color: Colors.redAccent, letterSpacing: 1)),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("CANCEL")),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('VERITAS AI: LIVE INTERROGATION', style: TextStyle(letterSpacing: 2, fontWeight: FontWeight.bold)),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            icon: const Icon(Icons.gpp_good_outlined, color: Colors.cyanAccent),
            onPressed: _verifyLogIntegrity,
            tooltip: "Verify Ledger Integrity",
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined, color: Colors.redAccent),
            onPressed: _showPurgeConfirmation,
            tooltip: "Purge Evidence Database",
          ),
        ],
      ),
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          border: Border.all(
            color: _isStressSpike ? Colors.redAccent.withOpacity(0.8) : Colors.transparent,
            width: 2,
          ),
        ),
        child: Column(
          children: [
            _buildCameraView(),
            if (_isRecording) _buildLiveWaveform(),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(24),
                child: _isLoading 
                  ? _buildLoading() 
                  : _result == null 
                    ? _buildControls() 
                    : _buildReport(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraView() {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return Container(height: 250, color: Colors.black, child: const Center(child: Text("CAMERA OFFLINE")));
    }
    return Container(
      height: 250,
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(
          color: _isStressSpike 
            ? Colors.redAccent 
            : (_isRecording ? Colors.redAccent.withOpacity(0.5) : Colors.cyanAccent.withOpacity(0.3)), 
          width: _isStressSpike ? 2 : 1
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: _isStressSpike ? [BoxShadow(color: Colors.redAccent.withOpacity(0.3), blurRadius: 10)] : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          children: [
            AspectRatio(aspectRatio: 4/3, child: CameraPreview(_cameraController!)),
            if (_isStressSpike)
              Positioned(
                top: 10,
                left: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(2)),
                  child: const Text("STRESS SPIKE", style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Colors.black)),
                ),
              ),
            Positioned(
              top: _isStressSpike ? 30 : 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Text(
                  "ID: $_subjectId",
                  style: const TextStyle(fontSize: 8, color: Colors.cyanAccent, fontFamily: 'monospace', fontWeight: FontWeight.bold),
                ),
              ),
            ),
            if (_isRecording)
              AnimatedAlign(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment(_targetPosition.dx * 2 - 1, _targetPosition.dy * 2 - 1),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                      size: const Size(100, 100),
                      painter: TargetCrosshairPainter(Colors.redAccent.withOpacity(0.6)),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      color: Colors.redAccent.withOpacity(0.6),
                      child: const Text("TARGET LOCKED", style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Colors.black)),
                    ),
                  ],
                ),
              ),
            if (_isLoading)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _scanController,
                  builder: (context, child) {
                    return CustomPaint(
                      painter: NeuralGridPainter(_scanController.value, Colors.cyanAccent),
                    );
                  },
                ),
              ),
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  children: [
                    _isRecording 
                      ? TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.8, end: 1.2),
                          duration: const Duration(milliseconds: 600),
                          builder: (context, value, child) => Transform.scale(
                            scale: value,
                            child: const Icon(Icons.favorite, color: Colors.redAccent, size: 12),
                          ),
                          onEnd: () {}, 
                        )
                      : const Icon(Icons.favorite_border, color: Colors.grey, size: 12),
                    const SizedBox(width: 4),
                    Text(
                      _isRecording ? (_isStressSpike ? "112 BPM" : "72 BPM") : "-- BPM",
                      style: const TextStyle(fontSize: 10, color: Colors.white70, fontFamily: 'monospace'),
                    ),
                  ],
                ),
              ),
            ),
            if (_isRecording)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: SizedBox(
                  height: 30,
                  child: CustomPaint(
                    painter: ECGLivePainter(Colors.redAccent.withOpacity(0.4)),
                  ),
                ),
              ),
            if (_isRecording)
              Positioned(
                bottom: 30,
                left: 0,
                right: 0,
                child: SizedBox(
                  height: 40,
                  child: CustomPaint(
                    painter: SpectrogramPainter(_spectrogramData, Colors.cyanAccent.withOpacity(0.2)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveWaveform() {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: _liveWave.map((val) => Container(
          width: 4,
          height: 60 * val,
          decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(2)),
        )).toList(),
      ),
    );
  }

  Widget _buildControls() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        GestureDetector(
          onTap: _toggleRecording,
          child: Container(
            width: 80, height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _isRecording ? Colors.redAccent : Colors.cyanAccent,
              boxShadow: [BoxShadow(color: (_isRecording ? Colors.red : Colors.cyan).withOpacity(0.5), blurRadius: 20)],
            ),
            child: Icon(_isRecording ? Icons.stop : Icons.mic, size: 40, color: Colors.black),
          ),
        ),
        const SizedBox(height: 20),
        Text(_isRecording ? "RECORDING AUDIT..." : "READY TO SCAN", style: const TextStyle(letterSpacing: 2, fontSize: 12)),
      ],
    );
  }

  Widget _buildLoading() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const CircularProgressIndicator(color: Colors.cyanAccent),
        const SizedBox(height: 20),
        Text(_statusMessage.toUpperCase(), style: const TextStyle(fontSize: 10, letterSpacing: 2)),
      ],
    );
  }

  Widget _buildReport() {
    final prob = (_result!['summary']['truth_probability'] * 100).toInt();
    return SingleChildScrollView(
      child: Column(
        children: [
          Text("$prob%", style: TextStyle(fontSize: 64, fontWeight: FontWeight.w900, color: prob > 50 ? Colors.greenAccent : Colors.redAccent)),
          const Text("TRUTH PROBABILITY", style: TextStyle(letterSpacing: 2, color: Colors.grey)),
          const SizedBox(height: 20),
          Text(_result!['summary']['overall_verdict'], textAlign: TextAlign.center),
          const SizedBox(height: 20),
          ElevatedButton(onPressed: () => setState(() => _result = null), child: const Text("RE-START PROTOCOL")),
        ],
      ),
    );
  }
}

class ECGLivePainter extends CustomPainter {
  final Color color;
  ECGLivePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    final path = Path();
    double x = 0;
    double y = size.height / 2;
    path.moveTo(x, y);

    while (x < size.width) {
      x += 10; path.lineTo(x, y);
      x += 5;  path.lineTo(x, y - 5);
      x += 5;  path.lineTo(x, y);
      x += 2;  path.lineTo(x, y + 5);
      x += 3;  path.lineTo(x, y - 15);
      x += 3;  path.lineTo(x, y + 8);
      x += 2;  path.lineTo(x, y);
      x += 10; path.lineTo(x, y);
      x += 10; path.lineTo(x, y - 6);
      x += 10; path.lineTo(x, y);
      x += 20; path.lineTo(x, y);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class WaveformPainter extends CustomPainter {
  final List<double> values;
  final Color color;

  WaveformPainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();
    final double step = size.width / (values.length - 1);

    for (int i = 0; i < values.length; i++) {
      double x = i * step;
      double y = size.height - (values[i] * size.height);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(path, paint);
    
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withOpacity(0.3), color.withOpacity(0.0)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    
    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    
    canvas.drawPath(fillPath, fillPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class NeuralGridPainter extends CustomPainter {
  final double scanProgress;
  final Color color;

  NeuralGridPainter(this.scanProgress, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = color.withOpacity(0.1)
      ..strokeWidth = 0.5;

    final dotPaint = Paint()
      ..color = color.withOpacity(0.3)
      ..style = PaintingStyle.fill;

    final scanLinePaint = Paint()
      ..color = color.withOpacity(0.5)
      ..strokeWidth = 2.0;

    const int rows = 8;
    const int cols = 10;
    final double rowHeight = size.height / rows;
    final double colWidth = size.width / cols;

    for (int i = 0; i <= rows; i++) {
      canvas.drawLine(Offset(0, i * rowHeight), Offset(size.width, i * rowHeight), gridPaint);
    }
    for (int i = 0; i <= cols; i++) {
      canvas.drawLine(Offset(i * colWidth, 0), Offset(i * colWidth, size.height), gridPaint);
    }

    final math.Random random = math.Random(42);
    for (int i = 0; i <= rows; i++) {
      for (int j = 0; j <= cols; j++) {
        if (random.nextDouble() > 0.7) {
          canvas.drawCircle(Offset(j * colWidth, i * rowHeight), 2, dotPaint);
        }
      }
    }

    final double scanY = size.height * scanProgress;
    canvas.drawLine(Offset(0, scanY), Offset(size.width, scanY), scanLinePaint);
    
    final glowPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, color.withOpacity(0.2), Colors.transparent],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromLTWH(0, scanY - 20, size.width, 40));
    
    canvas.drawRect(Rect.fromLTWH(0, scanY - 20, size.width, 40), glowPaint);
  }

  @override
  bool shouldRepaint(covariant NeuralGridPainter oldDelegate) => 
    oldDelegate.scanProgress != scanProgress;
}

class TargetCrosshairPainter extends CustomPainter {
  final Color color;
  TargetCrosshairPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final double cornerLen = 15;

    canvas.drawLine(Offset(0, 0), Offset(cornerLen, 0), paint);
    canvas.drawLine(Offset(0, 0), Offset(0, cornerLen), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width - cornerLen, 0), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width, cornerLen), paint);
    canvas.drawLine(Offset(0, size.height), Offset(cornerLen, size.height), paint);
    canvas.drawLine(Offset(0, size.height), Offset(0, size.height - cornerLen), paint);
    canvas.drawLine(Offset(size.width, size.height), Offset(size.width - cornerLen, size.height), paint);
    canvas.drawLine(Offset(size.width, size.height), Offset(size.width, size.height - cornerLen), paint);
    canvas.drawCircle(Offset(size.width/2, size.height/2), 2, paint..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class SpectrogramPainter extends CustomPainter {
  final List<List<double>> data;
  final Color color;

  SpectrogramPainter(this.data, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    final double sliceWidth = size.width / data.length;
    final double bandHeight = size.height / data[0].length;
    for (int i = 0; i < data.length; i++) {
      for (int j = 0; j < data[i].length; j++) {
        final double intensity = data[i][j];
        if (intensity < 0.05) continue;
        final paint = Paint()..color = color.withOpacity(intensity.clamp(0.0, 1.0))..style = PaintingStyle.fill;
        canvas.drawRect(Rect.fromLTWH(i * sliceWidth, size.height - (j + 1) * bandHeight, sliceWidth - 1, bandHeight - 1), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant SpectrogramPainter oldDelegate) => true;
}
