import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../providers/local_share_provider.dart';

class PairingQrSheet extends StatelessWidget {
  const PairingQrSheet({super.key, required this.payload});

  final String payload;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Conectar MuShare',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('En el otro dispositivo abre Compartir y toca “Escanear código”.',
                textAlign: TextAlign.center),
            const SizedBox(height: 22),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(14),
              child: QrImageView(
                data: payload,
                version: QrVersions.auto,
                size: 220,
                eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square,
                    color: Colors.black),
                dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: Colors.black),
              ),
            ),
          ]),
        ),
      );
}

class QrScannerScreen extends ConsumerStatefulWidget {
  const QrScannerScreen({super.key});

  @override
  ConsumerState<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends ConsumerState<QrScannerScreen> {
  bool _processing = false;

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_processing) return;
    final value =
        capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
    if (value == null) return;
    _processing = true;
    final paired = await ref.read(localShareProvider.notifier).pairFromQr(value);
    if (!mounted) return;
    if (paired) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Dispositivo conectado. Ya puedes enviar música.')));
      Navigator.pop(context);
    } else {
      _processing = false;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Este código no pertenece a MuShare.')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Escanear código MuShare')),
        body: Stack(fit: StackFit.expand, children: [
          MobileScanner(onDetect: _onDetect),
          const Positioned(
            left: 28,
            right: 28,
            top: 90,
            child: AspectRatio(
              aspectRatio: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.fromBorderSide(
                      BorderSide(color: Colors.white, width: 3)),
                  borderRadius: BorderRadius.all(Radius.circular(20)),
                ),
              ),
            ),
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 42,
            child: Text('Apunta al código QR que muestra el otro dispositivo.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 16)),
          ),
        ]),
      );
}
