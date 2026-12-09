import 'package:flutter/material.dart';

import 'modul_ljuska.dart';
import 'moduli_screen.dart' show bojaZarade;

// Modul zarada — svoj navbar, ekrani se dodaju u stavke.
class ZaradeScreen extends StatelessWidget {
  const ZaradeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ModulLjuska(
      naziv: 'Zarade',
      ikona: Icons.payments_rounded,
      boja: bojaZarade,
      stavke: [
        ModulStavka('Početna', Icons.dashboard_rounded),
        ModulStavka('Zaposleni', Icons.badge_rounded),
        ModulStavka('Obračun plata', Icons.calculate_rounded),
        ModulStavka('Doprinosi i porezi', Icons.account_balance_wallet_rounded),
        ModulStavka('Isplatne liste', Icons.description_rounded),
      ],
    );
  }
}
