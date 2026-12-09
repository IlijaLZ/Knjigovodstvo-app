import 'package:flutter/material.dart';

import 'modul_ljuska.dart';
import 'moduli_screen.dart' show bojaFinansijsko;

// Modul finansijskog knjigovodstva — svoj navbar, ekrani se dodaju u stavke.
class FinansijskoScreen extends StatelessWidget {
  const FinansijskoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ModulLjuska(
      naziv: 'Finansijsko',
      ikona: Icons.account_balance_rounded,
      boja: bojaFinansijsko,
      stavke: [
        ModulStavka('Početna', Icons.dashboard_rounded),
        ModulStavka('Kontni plan', Icons.account_tree_rounded),
        ModulStavka('Nalozi za knjiženje', Icons.edit_note_rounded),
        ModulStavka('Glavna knjiga', Icons.menu_book_rounded),
        ModulStavka('Kartice konta', Icons.receipt_long_rounded),
        ModulStavka('Partneri', Icons.handshake_rounded),
      ],
    );
  }
}
