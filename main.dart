// Single-file EVSE BLE App (Android/iOS/Windows)
// Replace all TODO_UUID_* with your ESP32 UUIDs

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const EVSEApp());
}

class EVSEApp extends StatelessWidget {
  const EVSEApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EVSE BLE Manager',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: HomePage(),
    );
  }
}

/* ----------------------- BLE CONFIG (EDIT UUIDS HERE) ----------------------- */

class EVSEConfig {
  final Uuid serviceUuid = Uuid.parse("TODO_UUID_SERVICE");
  final Uuid serialUuid = Uuid.parse("TODO_UUID_SERIAL");
  final Uuid nameUuid = Uuid.parse("TODO_UUID_NAME");
  final Uuid vendorUuid = Uuid.parse("TODO_UUID_VENDOR");
  final Uuid modelUuid = Uuid.parse("TODO_UUID_MODEL");
  final Uuid byUuid = Uuid.parse("TODO_UUID_BY");
  final Uuid dateUuid = Uuid.parse("TODO_UUID_DATE");
}

final evseConfig = EVSEConfig();

/* --------------------------- BLE SERVICE WRAPPER ---------------------------- */

class Ble {
  Ble._internal();
  static final Ble instance = Ble._internal();
  final FlutterReactiveBle ble = FlutterReactiveBle();

  Stream<DiscoveredDevice> scan(Uuid serviceUuid) =>
      ble.scanForDevices(withServices: [serviceUuid], scanMode: ScanMode.lowLatency);

  Stream<ConnectionStateUpdate> connect(String id) =>
      ble.connectToDevice(id: id, connectionTimeout: const Duration(seconds: 10));

  QualifiedCharacteristic qc(String id, Uuid s, Uuid c) =>
      QualifiedCharacteristic(deviceId: id, serviceId: s, characteristicId: c);

  Future<String> read(QualifiedCharacteristic qc) async {
    final bytes = await ble.readCharacteristic(qc);
    return utf8.decode(bytes);
  }

  Future<void> write(QualifiedCharacteristic qc, String value) async {
    final bytes = utf8.encode(value);
    await ble.writeCharacteristicWithResponse(qc, value: bytes);
  }
}

/* ------------------------------- HOME PAGE ---------------------------------- */

class HomePage extends StatefulWidget {
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  StreamSubscription? sub;
  final Map<String, DiscoveredDevice> devices = {};

  void startScan() {
    devices.clear();
    sub?.cancel();
    sub = Ble.instance.scan(evseConfig.serviceUuid).listen((d) {
      setState(() => devices[d.id] = d);
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = devices.values.toList();
    return Scaffold(
      appBar: AppBar(title: const Text("EVSE BLE Manager")),
      body: Column(
        children: [
          Row(
            children: [
              ElevatedButton(onPressed: startScan, child: const Text("Start Scan")),
              const SizedBox(width: 8),
              ElevatedButton(
                  onPressed: () => sub?.cancel(), child: const Text("Stop")),
            ],
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (c, i) {
                final d = list[i];
                return ListTile(
                  title: Text(d.name.isNotEmpty ? d.name : "Unknown"),
                  subtitle: Text(d.id),
                  trailing: ElevatedButton(
                    child: const Text("Open"),
                    onPressed: () {
                      sub?.cancel();
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => DevicePage(device: d)),
                      );
                    },
                  ),
                );
              },
            ),
          )
        ],
      ),
    );
  }
}

/* ---------------------------- DEVICE PAGE ----------------------------------- */

class DevicePage extends StatefulWidget {
  final DiscoveredDevice device;
  const DevicePage({required this.device});

  @override
  State<DevicePage> createState() => _DevicePageState();
}

class _DevicePageState extends State<DevicePage> {
  StreamSubscription? conn;
  ConnectionStateUpdate? state;
  bool loading = false;

  final serial = TextEditingController();
  final name = TextEditingController();
  final vendor = TextEditingController();
  final model = TextEditingController();
  final by = TextEditingController();
  final date = TextEditingController();

  @override
  void initState() {
    super.initState();
    connect();
  }

  Future<void> connect() async {
    setState(() => loading = true);
    conn = Ble.instance.connect(widget.device.id).listen((s) async {
      setState(() => state = s);
      if (s.connectionState == DeviceConnectionState.connected) {
        await readAll();
      }
    });
    setState(() => loading = false);
  }

  Future<void> readAll() async {
    setState(() => loading = true);
    final prefs = await SharedPreferences.getInstance();

    Future<void> readOne(Uuid cuuid, TextEditingController ctl, String key) async {
      final qc = Ble.instance.qc(widget.device.id, evseConfig.serviceUuid, cuuid);
      try {
        final val = await Ble.instance.read(qc);
        ctl.text = val;
        prefs.setString("${widget.device.id}_$key", val);
      } catch (_) {
        ctl.text = prefs.getString("${widget.device.id}_$key") ?? "";
      }
    }

    await readOne(evseConfig.serialUuid, serial, "serial");
    await readOne(evseConfig.nameUuid, name, "name");
    await readOne(evseConfig.vendorUuid, vendor, "vendor");
    await readOne(evseConfig.modelUuid, model, "model");
    await readOne(evseConfig.byUuid, by, "by");
    await readOne(evseConfig.dateUuid, date, "date");

    setState(() => loading = false);
  }

  Future<void> writeOne(Uuid cuuid, TextEditingController ctl, String key) async {
    final qc = Ble.instance.qc(widget.device.id, evseConfig.serviceUuid, cuuid);
    await Ble.instance.write(qc, ctl.text);
    final prefs = await SharedPreferences.getInstance();
    prefs.setString("${widget.device.id}_$key", ctl.text);
  }

  Widget field(String label, TextEditingController ctl, {bool writable = true}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: ctl,
        readOnly: !writable,
        decoration: InputDecoration(labelText: label, border: OutlineInputBorder()),
      ),
    );
  }

  @override
  void dispose() {
    conn?.cancel();
    serial.dispose();
    name.dispose();
    vendor.dispose();
    model.dispose();
    by.dispose();
    date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connected = state?.connectionState == DeviceConnectionState.connected;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.device.name.isNotEmpty ? widget.device.name : widget.device.id),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Text("Status: ${state?.connectionState}"),
                  const SizedBox(height: 12),

                  field("Serial Number", serial, writable: true),
                  field("Charger Name", name, writable: true),
                  field("Vendor", vendor, writable: false),
                  field("Model", model, writable: false),
                  field("Commissioned By", by, writable: true),
                  field("Commissioned Date (DD/MM/YYYY)", date, writable: true),

                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: !connected
                        ? null
                        : () async {
                            setState(() => loading = true);
                            try {
                              await writeOne(evseConfig.serialUuid, serial, "serial");
                              await writeOne(evseConfig.nameUuid, name, "name");
                              await writeOne(evseConfig.byUuid, by, "by");
                              await writeOne(evseConfig.dateUuid, date, "date");
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text("Saved to device")));
                            } catch (e) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text("Write error: $e")));
                            }
                            setState(() => loading = false);
                          },
                    child: const Text("Save"),
                  )
                ],
              ),
            ),
    );
  }
}
