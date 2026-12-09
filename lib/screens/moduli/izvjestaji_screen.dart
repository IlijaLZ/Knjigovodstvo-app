import 'package:flutter/material.dart';

import 'modul_ljuska.dart';
import 'moduli_screen.dart' show bojaIzvjestaji;

// Modul izvještaja — svoj navbar, ekrani se dodaju u stavke.
class IzvjestajiScreen extends StatelessWidget {
  const IzvjestajiScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ModulLjuska(
      naziv: 'Izvještaji',
      ikona: Icons.bar_chart_rounded,
      boja: bojaIzvjestaji,
      stavke: [
        ModulStavka('Pregled', Icons.dashboard_rounded),
        ModulStavka('Bilans stanja', Icons.balance_rounded),
        ModulStavka('Bilans uspjeha', Icons.trending_up_rounded),
        ModulStavka('Bruto bilans', Icons.table_chart_rounded),
        ModulStavka('PDV', Icons.percent_rounded),
      ],
    );
  }
}
