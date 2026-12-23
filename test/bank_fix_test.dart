import 'package:expense_tracker/bank.dart';
import 'package:expense_tracker/format.dart';
import 'package:expense_tracker/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  baseCur = 'EUR';
  test('Sparkasse: day and time of purchase', () {
    const csv = '"Auftragskonto";"Buchungstag";"Valutadatum";"Buchungstext";"Verwendungszweck";"Beguenstigter/Zahlungspflichtiger";"Betrag";"Waehrung"\n'
        '"DE1";"01.09.26";"01.09.26";"KARTENZAHLUNG";"Mobile Bezahlung ALDI//Luneburg/DE 2026-08-29T18:22 Debitk.12";"ALDI";"-4,43";"EUR"\n'
        '"DE1";"03.08.26";"03.08.26";"UEBERWEISUNG";"Echtzeit-Überweisung / Wert: 01.08.2026 DATUM 01.08.2026, 20.55 UHR";"FEDIR";"-3,00";"EUR"\n';
    final txs = parseBankCsv(csv).txs;
    expect(dateKey(txs[0].date), '2026-08-29');
    expect(txs[0].minutes, 18 * 60 + 22);
    expect(dateKey(txs[1].date), '2026-08-01');
    expect(txs[1].minutes, 20 * 60 + 55);
  });
  test('N26: amount currency from header, not Original Currency', () {
    const csv = '"Booking Date","Value Date","Partner Name","Partner Iban","Type","Payment Reference","Account Name","Amount (EUR)","Original Amount","Original Currency","Exchange Rate"\n'
        '"2026-10-14","2026-10-14","BIEDRONKA","","Presentment","","Main","-11.83","-51.16","PLN","4.32"\n'
        '"2026-10-15","2026-10-15","Budapest Cafe","","Presentment","","Main","-10.00","-3900","HUF","390"\n'
        '"2026-10-16","2026-10-16","REWE","","Presentment","","Main","-5.00","","",""\n';
    final txs = parseBankCsv(csv).txs;
    expect(txs.length, 3);
    expect(txs.every((t) => t.cur == 'EUR'), true);
  });
  test('second purchase of the same price is not hidden behind a used receipt', () {
    final r = Receipt(id: 'r1', store: 'Cafe', date: DateTime(2026, 9, 2), items: [Item(name: 'x', sum: 3.23, cat: 'food_other')]);
    final a = BankTx(id: 'a', date: DateTime(2026, 9, 2), amount: 3.23, partner: 'Cafe', purpose: '');
    matchTransactions([a], [r]);
    final b = BankTx(id: 'b', date: DateTime(2026, 8, 31), amount: 3.23, partner: 'Cafe', purpose: '');
    expect(matchTransactions([b], [r], all: [a, b]), 0);
    expect(b.status, 'new');
  });
  test('PDF ids are stable when Gemini rewords text', () {
    final a = txsFromStatement([(DateTime(2026, 9, 1), -4.43, 'ALDI', 'x', 'EUR')]);
    final b = txsFromStatement([(DateTime(2026, 9, 1), -4.43, 'Aldi Süd', 'y', 'EUR')]);
    expect(a.single.id, b.single.id);
  });
}
