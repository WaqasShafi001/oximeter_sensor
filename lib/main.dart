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
      addLog('⚠️ No serial devices found.');
      return;
    }
    selectedDevice = devices.first;
    addLog('Found ${devices.length} device(s): ${selectedDevice!.productName}');

    serial.getSerialMessageListener().receiveBroadcastStream().listen((event) {
      if (event is Uint8List) handleSerialBytes(event);
    });

    serial.getDeviceConnectionListener().receiveBroadcastStream().listen((
      event,
    ) {
      setState(() => isConnected = event == true);
      addLog('Connection: ${isConnected ? "🟢 Connected" : "🔴 Disconnected"}');
    });
  }

  Future<void> connectDevice() async {
    if (selectedDevice == null) return;
    final ok = await serial.connect(selectedDevice!, 38400);
    addLog(
      ok ? '✅ Connected to ${selectedDevice!.productName}' : '❌ Connect failed',
    );
  }

  Future<void> disconnectDevice() async {
    await serial.disconnect();
    addLog('🔌 Disconnected');
  }

  void handleSerialBytes(Uint8List chunk) {
    for (final b in chunk) {
      _buffer.add(b);
      // keep reasonable size
      if (_buffer.length > 100) _buffer.removeRange(0, _buffer.length - 100);

      // look for header
      if (_buffer.length >= 11) {
        for (int i = 0; i <= _buffer.length - 11; i++) {
          if (_buffer[i] == 0xAA &&
              _buffer[i + 1] == 0x55 &&
              _buffer[i + 2] == 0x53 &&
              _buffer[i + 3] == 0x07 &&
              _buffer[i + 4] == 0x01) {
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

    addLog(
      '📊 SpO₂=${spo2 ?? "--"}%  PR=${pr ?? "--"}bpm  PI=${pi?.toStringAsFixed(3) ?? "--"}',
    );
  }

  Future<void> sendQueryProductID() async {
    if (!isConnected) return;
    final cmd = Uint8List.fromList([0xAA, 0x55, 0xFF, 0x02, 0x01, 0xCA]);
    final ok = await serial.write(cmd);
    addLog(ok ? '📤 Sent Query Product ID' : '❌ Send failed');
  }

  void addLog(String text) {
    setState(() {
      logLines.add(text);
      if (logLines.length > 200) logLines.removeAt(0);
    });
  }

  @override
  void dispose() {
    serial.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('SMD Oximeter UART Monitor')),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  'Status: ${isConnected ? "🟢 Connected" : "🔴 Not Connected"}',
                ),
              ),
              if (spo2 != null || pr != null || pi != null)
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(
                    'SpO₂: ${spo2 ?? "--"}%   |   PR: ${pr ?? "--"} bpm   |   PI: ${pi?.toStringAsFixed(3) ?? "--"}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              const Divider(),
              Expanded(
                child: Container(
                  color: Colors.black,
                  child: ListView.builder(
                    itemCount: logLines.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Text(
                        logLines[index],
                        style: const TextStyle(
                          color: Colors.greenAccent,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const Divider(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ElevatedButton(
                    onPressed: connectDevice,
                    child: const Text('Connect'),
                  ),
                  ElevatedButton(
                    onPressed: sendQueryProductID,
                    child: const Text('Query PID'),
                  ),
                  ElevatedButton(
                    onPressed: disconnectDevice,
                    child: const Text('Disconnect'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
