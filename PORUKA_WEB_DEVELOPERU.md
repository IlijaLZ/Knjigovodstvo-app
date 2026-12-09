# Predajnica, otpremnica i prihod/rashod na početnoj — šta treba na API-ju

Ćao! U aplikaciji su napravljeni ekrani za **predajnicu** i **otpremnicu** (lista, nova, izmjena, kopija, izdavanje, brisanje/vraćanje, štampa, Excel) i kartice **Prihod / Rashod / Poslovni rezultat** na početnoj. Aplikacija već zove rute ispod, samo ih treba napraviti na serveru. Sve je po istom principu kao radni nalozi (`/work-orders`): isti statusi (`draft` / `issued`), ista paginacija (`data` + `meta`), meko brisanje, `restore`, `issue`, 422 sa `errors` po poljima.

Iznosi i količine mogu dolaziti kao string (`"12.5000"`), kao i do sada.

---

## 1. Predajnica (proizvodnja → magacin gotovih proizvoda)

Baza: `/companies/{company}/production-receipts`

**Šta radi:** korisnik bira gotove proizvode (koji imaju normativ) i količine. Materijal = normativ × količina. Kad se predajnica **izda**:
- iz magacina **Proizvodnja u toku** (`production`) skida se materijal po prosječnoj cijeni,
- u magacin **Gotovih proizvoda** (`finished_goods`) ulazi gotov proizvod u toj količini, sa vrijednošću = vrijednost utrošenog materijala (cijena po komadu = vrijednost / količina),
- ako nema dovoljno materijala na proizvodnji → **422** sa `errors.stock` i ništa se ne mijenja.

Korisnik može ručno promijeniti utrošenu količinu nekog materijala (kao "izdato" na radnom nalogu).

### Rute
| Metoda | Ruta | Napomena |
|---|---|---|
| GET | `/production-receipts` | query: `page`, `per_page`, `sort` (`date`), `direction` (`asc`/`desc`), `search` (početak broja predajnice), `status` (`draft`/`issued`), `trashed` (`with`/`only`) |
| GET | `/production-receipts/{id}` | sa stavkama i materijalima |
| POST | `/production-receipts` | kreira `draft` |
| PATCH | `/production-receipts/{id}` | samo `draft`; ako se pošalje `items`, zamjenjuju se sve stavke |
| POST | `/production-receipts/{id}/issue` | izdavanje (gore opisano) |
| DELETE | `/production-receipts/{id}` | meko, samo `draft` |
| POST | `/production-receipts/{id}/restore` | |

### Zahtjev (POST / PATCH)
```json
{
  "date": "2026-12-08",
  "receipt_number": "PR-001",
  "issued_by": "Marko Marković",
  "signed_by": null,
  "items": [
    {
      "article_id": 15,
      "quantity": 100,
      "materials": [ { "bom_item_id": 42, "issued_quantity": 12.5 } ]
    }
  ]
}
```
- `receipt_number` obavezan i jedinstven u firmi; `date` obavezan (ne u zaključenoj poslovnoj godini).
- `items[].article_id` je gotov proizvod sa normativom; proizvod se ne ponavlja.
- `items[].materials` je opcionalan: šalju se **samo ručno izmijenjene** utrošene količine; ostali materijali = normativ × količina.

### Odgovor (jedna predajnica, `data`)
```json
{
  "id": 1,
  "status": "draft",
  "date": "2026-12-08",
  "receipt_number": "PR-001",
  "issued_by": "Marko Marković",
  "signed_by": null,
  "source_warehouse": { "id": 2, "type": "production", "name": "Production" },
  "destination_warehouse": { "id": 3, "type": "finished_goods", "name": "Finished goods" },
  "items_count": 1,
  "total_value": null,
  "issued_at": null,
  "deleted_at": null,
  "items": [
    {
      "id": 10,
      "article_id": 15,
      "article_code": "GP-01",
      "article_name": "Hljeb",
      "unit_of_measure": "kom",
      "quantity": "100.0000",
      "materials": [
        {
          "id": 77,
          "bom_item_id": 42,
          "material_id": 8,
          "name": "Brašno",
          "unit_of_measure": "kg",
          "norm_quantity": "0.1200",
          "requested_quantity": "12.0000",
          "issued_quantity": "12.5000",
          "issued_value": null
        }
      ]
    }
  ]
}
```
- Oblik `items` je **isti kao `requisition.items` kod radnog naloga**.
- `issued_quantity`: u `draft` samo ako je ručno upisana (inače `null`); kad je izdata — stvarno utrošena količina.
- `issued_value` i `total_value`: `null` dok nije izdata; poslije izdavanja vrijednost po prosječnoj cijeni.
- U listi `items` ne treba, ali `items_count` i `total_value` trebaju.

---

## 2. Otpremnica (magacin gotovih proizvoda → kupac)

Baza: `/companies/{company}/delivery-notes`

**Šta radi:** korisnik bira kupca i gotove proizvode **bez normativa**, sa količinom i **prodajnom cijenom**. Kad se otpremnica **izda**:
- iz magacina **Gotovih proizvoda** skida se količina po prosječnoj cijeni (to je nabavna vrijednost prodate robe — `cost_value`),
- ako nema dovoljno na stanju → **422** sa `errors.stock`, ništa se ne mijenja.

Proizvode aplikacija bira sa postojeće rute `GET /stocks?warehouse_id=<gotovi proizvodi>&search=...` (vidi samo one sa količinom > 0), tako da tu ne treba ništa novo.

### Rute
| Metoda | Ruta | Napomena |
|---|---|---|
| GET | `/delivery-notes` | query: `page`, `per_page`, `sort` (`date`), `direction`, `search` (naziv kupca ili početak broja), `status`, `trashed` |
| GET | `/delivery-notes/{id}` | sa stavkama |
| POST | `/delivery-notes` | kreira `draft` |
| PATCH | `/delivery-notes/{id}` | samo `draft`; `items` zamjenjuje sve stavke |
| POST | `/delivery-notes/{id}/issue` | izdavanje (gore opisano) |
| DELETE | `/delivery-notes/{id}` | meko, samo `draft` |
| POST | `/delivery-notes/{id}/restore` | |

### Zahtjev (POST / PATCH)
```json
{
  "customer_id": 4,
  "date": "2026-12-08",
  "delivery_number": "OT-001",
  "issued_by": "Marko Marković",
  "signed_by": "Petar Petrović",
  "items": [
    { "article_id": 15, "quantity": 40, "price": 2.5 }
  ]
}
```
- `customer_id` obavezan (kupac firme), `delivery_number` obavezan i jedinstven u firmi, `date` obavezan.
- `items[].article_id` je gotov proizvod (`finished_product`), `quantity` > 0, `price` > 0 (prodajna cijena po JM). Proizvod se ne ponavlja.

### Odgovor (jedna otpremnica, `data`)
```json
{
  "id": 1,
  "status": "issued",
  "date": "2026-12-08",
  "delivery_number": "OT-001",
  "customer_id": 4,
  "customer_name": "Market d.o.o.",
  "issued_by": "Marko Marković",
  "signed_by": "Petar Petrović",
  "source_warehouse": { "id": 3, "type": "finished_goods", "name": "Finished goods" },
  "items_count": 1,
  "total_value": "100.00",
  "issued_at": "2026-12-08T10:15:00Z",
  "deleted_at": null,
  "items": [
    {
      "id": 5,
      "article_id": 15,
      "article_code": "GP-01",
      "article_name": "Hljeb",
      "unit_of_measure": "kom",
      "quantity": "40.0000",
      "price": "2.5000",
      "cost_value": "61.20"
    }
  ]
}
```
- `total_value` = Σ `quantity × price` (prodajna vrijednost), i u listi.
- `cost_value` = nabavna vrijednost po prosječnoj cijeni; `null` dok nije izdata.

---

## 3. Početna: prihod, rashod, poslovni rezultat

U postojeći `GET /companies/{company}/dashboard` dodati u `data`:
```json
"finances": {
  "date_from": "2026-01-01",
  "date_to": "2026-12-31",
  "revenue": "15400.00",
  "expenses": "9820.50",
  "result": "5579.50"
}
```
- Period: tekuća (otvorena) poslovna godina firme.
- `revenue` (prihod) = Σ `total_value` **izdatih, neobrisanih** otpremnica u periodu.
- `expenses` (rashod) = Σ `cost_value` tih istih otpremnica (nabavna vrijednost prodate robe).
- `result` = `revenue − expenses` (može biti negativan → aplikacija ga prikaže crveno kao gubitak).
- Dok `finances` ne postoji, aplikacija na karticama piše „Nema podataka o prodaji“, tako da se ništa ne ruši.

Ako želite da rashod obuhvati i nešto drugo (npr. troškove koji nisu vezani za prodatu robu), javite pa ćemo uskladiti tekst na karticama.

---

## 4. Analitička kartica (`/articles/{article}/stock-card`) — vrste promjena

Aplikacija prevodi polje `type` na srpski. Za nove dokumente molim ove vrijednosti:
- `production_consumption` — predajnica, izlaz materijala iz Proizvodnje u toku
- `finished_goods_receipt` — predajnica, ulaz gotovog proizvoda u Magacin gotovih proizvoda
- `delivery_issue` — otpremnica, izlaz iz Magacina gotovih proizvoda

Postojeće (`purchase_receipt`, `requisition_issue`, `production_receipt`) ostaju kako jesu. Ako na serveru postoje još neke vrste, pošaljite spisak da ih dodam u prevod.

---

## Ukratko — kretanje robe
1. **Kalkulacija** → repromaterijal ulazi u *Magacin repromaterijala* (postoji).
2. **Radni nalog** (izdat) → materijal iz *repromaterijala* u *Proizvodnju u toku* (postoji).
3. **Predajnica** (izdata) → materijal izlazi iz *Proizvodnje u toku*, gotov proizvod ulazi u *Gotove proizvode* (**novo**).
4. **Otpremnica** (izdata) → gotov proizvod izlazi iz *Gotovih proizvoda* prema kupcu; ulazi u prihod/rashod (**novo**).

Hvala!

---

## 5. Predajnica: utrošak materijala po prosjeku Proizvodnje u toku

Isti artikal (npr. tkanina) ima **različitu prosječnu cijenu** u Magacinu repromaterijala i u Proizvodnji u toku. Server sada pri izdavanju predajnice uzima prosjek iz **Magacina repromaterijala**, a to je pogrešno.

Utrošeni materijal (izlaz iz Proizvodnje u toku, `production_consumption`) mora se vrednovati po **prosječnoj nabavnoj cijeni tog artikla u Proizvodnji u toku** (magacin iz kojeg izlazi), na stanju prije predajnice:

```
price     = balance_value / balance_quantity   (Proizvodnja u toku, prije predajnice)
value_out = quantity_out × price
```

Primjer (tkanina, Proizvodnja u toku): trebovanja 124,17 + 145,72 + 145,72 = 415,61 € za 15 kom → prosjek 27,71 €; predajnica troši 5 kom → 138,54 €; ostaje 10 kom = 277,07 €.

Ta vrijednost ulazi i u cijenu koštanja gotovog proizvoda (`finished_goods_receipt`, value_in) i u rashod na Početnoj.

Aplikacija vrijednosti izlaza ne računa: prikazuje `value_in`, `value_out`, `balance_value` i `balance_quantity` sa servera, a prosječnu cijenu sa 3 decimale.

## 6. Prosječna cijena: stanje magacina ≠ kartica

Tkanina, Proizvodnja u toku: `/stocks` vraća `average_price` = **27,708**, a kartica za isto stanje ima `balance_value` 277,073 / `balance_quantity` 10 = 27,7073 → **27,707**.

Pravi prosjek je 415,61 / 15 = 27,70733…, dakle 27,707. Molim da `average_price` na `/stocks` bude `value / quantity` tog stanja (zaokruženo na 3 decimale, half-up), isto kao na kartici, da se dva ekrana slažu.
