import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_serial_communication/flutter_serial_communication.dart';
import 'package:flutter_serial_communication/models/device_info.dart';

void main() => runApp(const OximeterApp());

class OximeterApp extends StatefulWidget {
  const OximeterApp({super.key});
  @override
  State<OximeterApp> createState() => _OximeterAppState();
}

class _OximeterAppState extends State<OximeterApp> {
  final FlutterSerialCommunication serial = FlutterSerialCommunication();

  List<DeviceInfo> devices = [];
  DeviceInfo? selectedDevice;
  bool isConnected = false;

  final List<String> logLines = [];
  final List<int> _buffer = [];
  final ScrollController _scrollController = ScrollController();

  double? spo2;
  int? pr;
  double? pi;

  @override
  void initState() {
    super.initState();
    initSerial();
  }

  Future<void> initSerial() async {
    devices = await serial.getAvailableDevices();
    if (devices.isEmpty) {
      addLog('No device');
      return;
    }
    selectedDevice = devices.first;
    addLog('Ready: ${selectedDevice!.productName}');

    serial.getSerialMessageListener().receiveBroadcastStream().listen((event) {
      if (event is Uint8List) handleSerialBytes(event);
    });

    serial.getDeviceConnectionListener().receiveBroadcastStream().listen((event) {
      setState(() => isConnected = event == true);
      addLog(isConnected ? 'Connected' : 'Disconnected');
    });
  }

  Future<void> connectDevice() async {
    if (selectedDevice == null) return;
    final ok = await serial.connect(selectedDevice!, 38400);
    addLog(ok ? 'Connected' : 'Failed');
  }

  Future<void> disconnectDevice() async {
    await serial.disconnect();
    addLog('Disconnected');
  }

  void handleSerialBytes(Uint8List chunk) {
    for (final b in chunk) {
      _buffer.add(b);
      if (_buffer.length > 100) _buffer.removeRange(0, _buffer.length - 100);

      if (_buffer.length >= 11) {
        for (int i = 0; i <= _buffer.length - 11; i++) {
          if (_buffer[i] == 0xAA && _buffer[i + 1] == 0x55 && _buffer[i + 2] == 0x53 && _buffer[i + 3] == 0x07 && _buffer[i + 4] == 0x01) {
            final frame = _buffer.sublist(i, i + 11);
            parseParameterFrame(frame);
            _buffer.removeRange(0, i + 11);
            break;
          }
        }
      }
    }
  }

  void parseParameterFrame(List<int> frame) {
    if (frame.length != 11) return;
    final spo2Val = frame[5];
    final prVal = (frame[7] << 8) | frame[6];
    final piVal = frame[8] / 1000.0;

    setState(() {
      spo2 = spo2Val == 0 ? null : spo2Val.toDouble();
      pr = prVal == 0 ? null : prVal;
      pi = piVal == 0 ? null : piVal;
    });

    addLog('SpO₂ ${spo2 ?? "--"}% | PR ${pr ?? "--"} bpm | PI ${(pi ?? 0).toStringAsFixed(3)}');
  }

  Future<void> sendQueryProductID() async {
    if (!isConnected) return;
    final cmd = Uint8List.fromList([0xAA, 0x55, 0xFF, 0x02, 0x01, 0xCA]);
    final ok = await serial.write(cmd);
    addLog(ok ? 'Query sent' : 'Send failed');
  }

  void addLog(String text) {
    final time = '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}:${DateTime.now().second.toString().padLeft(2, '0')}';
    setState(() {
      logLines.add('[$time] $text');
      if (logLines.length > 150) logLines.removeAt(0);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(_scrollController.position.maxScrollExtent, duration: const Duration(milliseconds: 100), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    serial.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        fontFamily: 'Roboto',
        textTheme: const TextTheme(
          bodyMedium: TextStyle(fontFamily: 'Roboto', color: Colors.white),
        ),
      ),
      home: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              // Top Status Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Row(
                  children: [
                    const Text(
                      'SMD OXIMETER',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white70,
                        letterSpacing: 2,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isConnected ? const Color(0xFF00C853) : const Color(0xFFFF1744),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        isConnected ? 'ONLINE' : 'OFFLINE',
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 30),

              // Vital Signs — LARGE, CENTERED
              Expanded(
                flex: 3,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // SpO₂
                    _vitalDisplay(
                      label: 'SpO₂',
                      value: spo2,
                      unit: '%',
                      color: const Color(0xFF00E5FF),
                      icon: Icons.water_drop,
                    ),
                    const SizedBox(width: 60),
                    // Pulse Rate
                    _vitalDisplay(
                      label: 'PR',
                      value: pr?.toDouble(),
                      unit: 'bpm',
                      color: const Color(0xFFFF4081),
                      icon: Icons.favorite,
                    ),
                  ],
                ),
              ),

              // PI — Below, smaller
              if (pi != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: _piDisplay(),
                ),

              // Log Area — Bottom Panel
              Expanded(
                flex: 2,
                child: Container(
                  width: double.infinity,
                  color: const Color(0xFF0D1117),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.terminal, size: 14, color: Color(0xFF00BCD4)),
                          const SizedBox(width: 6),
                          const Text('SERIAL LOG', style: TextStyle(fontSize: 11, color: Color(0xFF00BCD4), fontWeight: FontWeight.bold)),
                          const Spacer(),
                          TextButton(
                            onPressed: () => setState(() => logLines.clear()),
                            child: const Text('CLEAR', style: TextStyle(fontSize: 10, color: Colors.grey)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: ListView.builder(
                          controller: _scrollController,
                          itemCount: logLines.length,
                          itemBuilder: (context, i) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 0.5),
                              child: Text(
                                logLines[i],
                                style: TextStyle(
                                  fontFamily: 'Roboto Mono',
                                  fontSize: 10,
                                  color: _logColor(logLines[i]),
                                  height: 1.3,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Control Buttons — Bottom Row
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                color: Colors.black,
                child: Row(
                  children: [
                    _controlBtn('CONNECT', Icons.link, connectDevice, const Color(0xFF00C853)),
                    const SizedBox(width: 16),
                    _controlBtn('QUERY', Icons.send, sendQueryProductID, const Color(0xFF2196F3)),
                    const SizedBox(width: 16),
                    _controlBtn('DISCONNECT', Icons.link_off, disconnectDevice, const Color(0xFFFF1744)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vitalDisplay({
    required String label,
    required double? value,
    required String unit,
    required Color color,
    required IconData icon,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 28, color: color),
        const SizedBox(height: 8),
        Text(
          value != null ? value.toInt().toString() : '--',
          style: TextStyle(
            fontSize: 64,
            fontWeight: FontWeight.w300,
            color: value != null ? Colors.white : Colors.grey,
            height: 1,
          ),
        ),
        Text(
          unit,
          style: TextStyle(fontSize: 18, color: color, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 14, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _piDisplay() {
    return Column(
      children: [
        const Text('PI', style: TextStyle(fontSize: 14, color: Colors.white70)),
        const SizedBox(height: 4),
        Text(
          pi!.toStringAsFixed(3),
          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w300, color: Colors.white),
        ),
      ],
    );
  }

  Widget _controlBtn(String label, IconData icon, VoidCallback onPressed, Color color) {
    return Expanded(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          backgroundColor: color.withOpacity(0.15),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: color.withOpacity(0.5)),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Color _logColor(String line) {
    if (line.contains('Connected')) return const Color(0xFF00C853);
    if (line.contains('Disconnected') || line.contains('Failed')) return const Color(0xFFFF1744);
    if (line.contains('SpO₂') || line.contains('PR') || line.contains('PI')) return const Color(0xFF00E5FF);
    if (line.contains('Query')) return const Color(0xFFFFD54F);
    return const Color(0xFF757575);
  }
}