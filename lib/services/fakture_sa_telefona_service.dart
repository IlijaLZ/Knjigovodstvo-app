import 'dart:async';

import 'package:dart_pusher_channels/dart_pusher_channels.dart';
import 'package:flutter/foundation.dart';

import '../config/pusher_config.dart';
import 'api_client.dart';

// Faktura slikana telefonom, a čitana na računaru.
//
// Računar, dok je otvorena nova kalkulacija, drži socket (Pusher) na
// presence kanalu korisnika i firme. Serveru ništa ne šalje, samo čeka
// event "invoice-handoff.received". Po kanalu server zna koji su računari
// otvoreni i to vraća telefonu. Telefon pošalje fajl na izabrani računar;
// računar ga preuzme, obriše sa servera i pročita (parse-invoice).
//
// Id uređaja je session_id iz prijave (ne mijenja se pri osvježavanju
// tokena).

class RacunarNaVezi {
  final String uredjajId;
  final String naziv;

  const RacunarNaVezi({required this.uredjajId, required this.naziv});

  factory RacunarNaVezi.fromJson(Map<String, dynamic> json) => RacunarNaVezi(
    uredjajId: json['device_id'].toString(),
    naziv: (json['device_name'] as String?)?.trim().isNotEmpty == true
        ? json['device_name'] as String
        : 'Računar',
  );
}

class FakturaSaTelefona {
  final int id;
  final String nazivFajla;
  final String? posiljalac;
  final String? zaUredjaj;

  const FakturaSaTelefona({
    required this.id,
    required this.nazivFajla,
    this.posiljalac,
    this.zaUredjaj,
  });

  factory FakturaSaTelefona.fromJson(Map<String, dynamic> json) =>
      FakturaSaTelefona(
        id: (json['id'] as num).toInt(),
        nazivFajla: (json['file_name'] as String?) ?? 'faktura.jpg',
        posiljalac: json['sender_device_name'] as String?,
        zaUredjaj: json['target_device_id']?.toString(),
      );
}

List<T> _lista<T>(Object? data, T Function(Map<String, dynamic>) map) =>
    data is List
    ? [
        for (final x in data)
          if (x is Map) map(x.cast<String, dynamic>()),
      ]
    : const [];

class FaktureSaTelefonaService {
  final ApiClient _client = ApiClient();

  String _baza(int companyId) => '/companies/$companyId/invoice-handoffs';

  // GET /companies/{company}/invoice-handoffs/inbox — računar: fakture koje
  // su stigle dok nije bio spojen. Poziva se samo pri (ponovnom) spajanju.
  Future<List<FakturaSaTelefona>> pristigle(int companyId) async {
    final body = await _client.get('${_baza(companyId)}/inbox');
    return _lista(body['data'], FakturaSaTelefona.fromJson);
  }

  // GET /companies/{company}/invoice-handoffs/devices — telefon: računari
  // ovog korisnika koji trenutno imaju otvorenu novu kalkulaciju.
  Future<List<RacunarNaVezi>> racunariNaVezi(int companyId) async {
    final body = await _client.get('${_baza(companyId)}/devices');
    return _lista(body['data'], RacunarNaVezi.fromJson);
  }

  // POST /companies/{company}/invoice-handoffs — telefon šalje fajl računaru.
  Future<void> posalji(
    int companyId, {
    required String racunarId,
    required List<int> bajtovi,
    required String nazivFajla,
  }) => _client.postFajl(
    _baza(companyId),
    polje: 'file',
    bajtovi: bajtovi,
    nazivFajla: nazivFajla,
    polja: {'target_device_id': racunarId},
    timeout: const Duration(seconds: 60),
  );

  // GET /companies/{company}/invoice-handoffs/{id}/file — sirovi fajl.
  Future<Uint8List> preuzmi(int companyId, int id) =>
      _client.getBajtove('${_baza(companyId)}/$id/file');

  // DELETE /companies/{company}/invoice-handoffs/{id} — preuzeto, briše se.
  Future<void> obrisi(int companyId, int id) =>
      _client.delete('${_baza(companyId)}/$id');
}

// Računar: socket na kanalu presence-fakture.{korisnik}.{firma} dok je
// otvorena nova kalkulacija. Pri svakom (ponovnom) spajanju pokupi inbox,
// a dalje samo sluša evente. pokreni() / zaustavi() po jednom.
class PrijemSaTelefona {
  static const _event = 'invoice-handoff.received';

  final int firmaId;
  final int korisnikId;
  final String uredjajId;
  final void Function(FakturaSaTelefona) stigla;

  final FaktureSaTelefonaService _service = FaktureSaTelefonaService();
  final List<StreamSubscription<Object?>> _pretplate = [];
  PusherChannelsClient? _klijent;
  PresenceChannel? _kanal;

  PrijemSaTelefona({
    required this.firmaId,
    required this.korisnikId,
    required this.uredjajId,
    required this.stigla,
  });

  void pokreni() {
    final klijent = PusherChannelsClient.websocket(
      options: PusherChannelsOptions.fromCluster(
        scheme: 'wss',
        cluster: PusherConfig.cluster,
        key: PusherConfig.key,
        host: 'pusher.com',
        port: 443,
        shouldSupplyMetadataQueries: true,
        metadata: PusherChannelsOptionsMetadata.byDefault(),
      ),
      // Bez mreže: pokušava ponovo, najčešće svakih 10 s (samo prema
      // Pusheru, naš server se ne zove).
      minimumReconnectDelayDuration: const Duration(seconds: 10),
      connectionErrorHandler: (greska, trag, ponovo) {
        debugPrint('Pusher veza nije uspjela: $greska');
        ponovo();
      },
    );
    final kanal = klijent.presenceChannel(
      'presence-fakture.$korisnikId.$firmaId',
      authorizationDelegate: _Autorizacija(),
    );
    _klijent = klijent;
    _kanal = kanal;

    _pretplate
      ..add(
        klijent.onConnectionEstablished.listen(
          (_) => kanal.subscribeIfNotUnsubscribed(),
        ),
      )
      // I nakon ponovnog spajanja (ponovna pretplata) — pokupi propušteno.
      ..add(kanal.whenSubscriptionSucceeded().listen((_) => _pokupiInbox()))
      ..add(
        kanal.bind(_event).listen((e) {
          final podaci = e.tryGetDataAsMap();
          if (podaci == null) return;
          try {
            _primi(FakturaSaTelefona.fromJson(podaci));
          } catch (greska) {
            debugPrint('Neispravan event $_event: $greska');
          }
        }),
      );

    unawaited(klijent.connect());
  }

  void zaustavi() {
    for (final p in _pretplate) {
      unawaited(p.cancel());
    }
    _pretplate.clear();
    _kanal?.unsubscribe();
    _klijent?.dispose();
    _kanal = null;
    _klijent = null;
  }

  Future<void> _pokupiInbox() async {
    try {
      final pristigle = await _service.pristigle(firmaId);
      pristigle.forEach(_primi);
    } catch (e) {
      debugPrint('Inbox faktura sa telefona nije učitan: $e');
    }
  }

  // Samo fakture poslane baš ovom računaru.
  void _primi(FakturaSaTelefona f) {
    if (_klijent == null) return;
    if (f.zaUredjaj != null && f.zaUredjaj != uredjajId) return;
    stigla(f);
  }
}

// Autorizacija presence kanala preko našeg API-ja; token se čita (i po
// potrebi osvježava) pri svakoj autorizaciji, ne jednom.
class _Autorizacija
    implements
        EndpointAuthorizableChannelAuthorizationDelegate<
          PresenceChannelAuthorizationData
        > {
  final ApiClient _client = ApiClient();

  @override
  EndpointAuthFailedCallback? get onAuthFailed =>
      (greska, trag) => debugPrint('Pusher autorizacija nije uspjela: $greska');

  @override
  Future<PresenceChannelAuthorizationData> authorizationData(
    String socketId,
    String channelName,
  ) async {
    final body = await _client.postFormu('/broadcasting/auth', {
      'socket_id': socketId,
      'channel_name': channelName,
    });
    return PresenceChannelAuthorizationData(
      authKey: body['auth'] as String,
      channelDataEncoded: body['channel_data'] as String,
    );
  }
}
