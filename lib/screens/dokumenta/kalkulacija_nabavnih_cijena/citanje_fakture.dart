import 'dart:async';

import 'package:flutter/material.dart';

import '../../../widgets/logo.dart';
import '../../../widgets/magacin_ui.dart';

// Dok server čita fakturu (10–60 s): Kalkulino sa lupom provlači fakturu
// kroz šape (animirani WebP) na mint krugu, a ispod se smjenjuju koraci.
class CitanjeFakture extends StatefulWidget {
  // Odakle je faktura stigla (npr. "iPhone"), kad je slikana telefonom.
  final String? saTelefona;

  const CitanjeFakture({super.key, this.saTelefona});

  @override
  State<CitanjeFakture> createState() => _CitanjeFaktureState();
}

class _CitanjeFaktureState extends State<CitanjeFakture> {
  static const _koraci = [
    'Čitam zaglavlje fakture…',
    'Prepisujem stavke…',
    'Računam rabate…',
    'Provjeravam zbirove…',
    'Tražim artikle u šifarniku…',
    'Još malo, slažem podatke…',
  ];

  Timer? _timer;
  int _korak = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 2600), (_) {
      if (_korak < _koraci.length - 1) setState(() => _korak++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(26, 24, 26, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 196,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      // Mint krug iza Kalkulina (kao u praznim stanjima).
                      Positioned(
                        bottom: 14,
                        child: Container(
                          width: 154,
                          height: 154,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: mintSvijetlo,
                            border: Border.all(
                              color: mint.withValues(alpha: 0.45),
                              width: 6,
                            ),
                          ),
                        ),
                      ),
                      const Positioned(
                        bottom: 6,
                        child: Zec(PozaZeca.citaFakturuAnimacija, visina: 184),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (widget.saTelefona != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: akcentSvijetlo,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.phone_iphone_rounded,
                          size: 15,
                          color: akcentAplikacije,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Stigla sa telefona (${widget.saTelefona})',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: akcentAplikacije,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const Text(
                  'Kalkulino čita fakturu',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: MagacinBoje.naslov,
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  transitionBuilder: (dijete, animacija) => FadeTransition(
                    opacity: animacija,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 0.4),
                        end: Offset.zero,
                      ).animate(animacija),
                      child: dijete,
                    ),
                  ),
                  child: Text(
                    _koraci[_korak],
                    key: ValueKey(_korak),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: akcentAplikacije,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: const LinearProgressIndicator(
                    minHeight: 5,
                    color: akcentAplikacije,
                    backgroundColor: akcentSvijetlo,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Može potrajati do jednog minuta.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: MagacinBoje.priguseno),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
