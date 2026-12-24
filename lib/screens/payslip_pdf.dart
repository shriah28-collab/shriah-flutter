// Port of src/lib/payslip-print.ts + src/lib/manual-summary.ts — envelope slips (225 × 115 mm) and the pay summary.
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/session.dart';
import '../logic/payroll.dart';
import '../core/log.dart';
import '../ui/widgets.dart' show toast;

String _f(num n) => NumberFormat('#,##0.00').format(n);
String _f0(num n) => NumberFormat('#,##0.##').format(n);

String slipMonthLabel(String iso) => DateFormat('MMMM yyyy').format(DateTime.parse(iso.length == 7 ? '$iso-01' : iso));
String payDateLabel(String iso) {
  final d = DateTime.parse(iso.length == 7 ? '$iso-01' : iso);
  return DateFormat('d MMM yyyy').format(DateTime(d.year, d.month + 1, 1));
}

/// Same fields as PayslipRow in payslip-print.ts (layout == 'manual' for hand-typed slips).
Map<String, dynamic> slipRow(Map<String, dynamic> s) => {
      for (final k in ['basic', 'absent_days', 'absence_deduction', 'overtime_hours', 'overtime_amount', 'bonus', 'advance_deduction', 'penalty', 'net'])
        k: toNum(s[k]),
      ...s.map((k, v) => MapEntry(k, v)),
    };

const _grey = PdfColor.fromInt(0xFF888888);
const _light = PdfColor.fromInt(0xFFEEEEEE);
const _mm = PdfPageFormat.mm;

pw.Widget _box(pw.Widget child, {double w = .25, PdfColor? fill}) => pw.Container(
      decoration: pw.BoxDecoration(
          border: pw.Border.all(color: w > .3 ? PdfColors.black : _grey, width: w * _mm), borderRadius: pw.BorderRadius.circular(1.2 * _mm), color: fill),
      child: child,
    );

pw.Widget _k(String s) => pw.Text(s.toUpperCase(), style: const pw.TextStyle(fontSize: 6.5, letterSpacing: .6, color: PdfColor.fromInt(0xFF555555)));
pw.Widget _h(String s) => pw.Container(
      width: double.infinity,
      color: _light,
      padding: pw.EdgeInsets.symmetric(horizontal: 2.4 * _mm, vertical: 1 * _mm),
      child: pw.Text(s.toUpperCase(), style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, letterSpacing: .6)),
    );
pw.Widget _r(String l, num v, {String extra = '', bool minus = false, bool bold = false}) => pw.Expanded(
      child: pw.Container(
        padding: pw.EdgeInsets.symmetric(horizontal: 2.4 * _mm),
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFBBBBBB), width: .5))),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('$l$extra', style: pw.TextStyle(fontSize: 8.5, fontWeight: bold ? pw.FontWeight.bold : null)),
          pw.Text('${minus ? '− ' : ''}${_f(v)}', style: pw.TextStyle(fontSize: 8.5, fontWeight: bold ? pw.FontWeight.bold : null)),
        ]),
      ),
    );
pw.Widget _t(String l, num v) => pw.Container(
      color: _light,
      padding: pw.EdgeInsets.symmetric(horizontal: 2.4 * _mm, vertical: 1.2 * _mm),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(l, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
        pw.Text(_f(v), style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
      ]),
    );

pw.Widget _net(String label, num net, String sub, {double size = 17}) => _box(
      pw.Padding(
        padding: pw.EdgeInsets.all(1.5 * _mm),
        child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
          _k(label),
          pw.SizedBox(height: 1 * _mm),
          pw.Text('SAR ${_f0(net)}', style: pw.TextStyle(fontSize: size, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 1 * _mm),
          _k(sub),
        ]),
      ),
      w: .5,
    );

pw.Page _slipPage(Map<String, dynamic> p, List<Map<String, dynamic>> shops) {
  final manual = p['layout'] == 'manual';
  final cols = shops.length > 6 ? 4 : 3;
  num v(String k) => toNum(p[k]);
  final earn = v('basic') + v('overtime_amount') + v('bonus');
  final shopBoxes = [
    for (final s in shops)
      pw.Container(
        height: 5.8 * _mm,
        padding: pw.EdgeInsets.symmetric(horizontal: 1.5 * _mm),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _grey, width: .25 * _mm), borderRadius: pw.BorderRadius.circular(1.2 * _mm)),
        child: pw.Row(children: [
          pw.Container(
            width: 3.4 * _mm,
            height: 3.4 * _mm,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(border: pw.Border.all(width: .35 * _mm), borderRadius: pw.BorderRadius.circular(.7 * _mm)),
            child: (s['id'] == p['shop_id'] || (p['shop_id'] == null && s['name'] == p['shop_name']))
                ? pw.SvgImage(
                    svg:
                        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><path d="M1.5 5.5 L4 8 L8.5 2" stroke="black" stroke-width="1.6" fill="none"/></svg>')
                : null,
          ),
          pw.SizedBox(width: 1.6 * _mm),
          pw.Expanded(child: ptext('${s['name']}', size: 8)),
        ]),
      ),
  ];
  final grid = <pw.Widget>[];
  for (var i = 0; i < shopBoxes.length; i += cols) {
    grid.add(pw.Padding(
      padding: pw.EdgeInsets.only(bottom: 1.6 * _mm),
      child: pw.Row(children: [
        for (var j = 0; j < cols; j++) ...[
          if (j > 0) pw.SizedBox(width: 2 * _mm),
          pw.Expanded(child: i + j < shopBoxes.length ? shopBoxes[i + j] : pw.SizedBox()),
        ],
      ]),
    ));
  }

  pw.Widget body;
  if (manual) {
    final thisDue = v('this_due'), oldDue = v('old_due'), total = thisDue + oldDue, cut = v('advance_deduction');
    final still = ((total - cut) * 100).round() / 100;
    body = pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Expanded(
          flex: 2,
          child: _box(pw.Column(
              children: [_h('Earnings'), _r('Basic salary', v('basic')), _r('Overtime', v('overtime_amount')), _r('Bonus', v('bonus')), _t('Total', earn)]))),
      pw.SizedBox(width: 3 * _mm),
      pw.Expanded(
        flex: 3,
        child: _box(pw.Column(children: [
          _h('Deduction'),
          _r('This month due', thisDue),
          _r('Old due', oldDue),
          _r('Total due', total, bold: true),
          _r('Deduction from total due', cut, minus: true),
          _t('Advance still due', still < 0 ? 0 : still),
        ])),
      ),
      pw.SizedBox(width: 3 * _mm),
      pw.Expanded(flex: 2, child: _net('Cash in envelope', v('net'), '${_f0(earn)} − ${_f0(cut)}', size: 19)),
    ]);
  } else {
    final ded = v('absence_deduction') + v('advance_deduction') + v('penalty');
    final after = p['advance_due_after'] == null ? null : toNum(p['advance_due_after']);
    final prev = p['advance_prev_due'] != null ? toNum(p['advance_prev_due']) : (after != null ? after + v('advance_deduction') : null);
    body = pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Expanded(
        flex: 17,
        child: pw.Column(children: [
          pw.Expanded(
            child: _box(pw.Column(children: [
              pw.Expanded(
                child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
                  pw.Expanded(
                      child: pw.Column(children: [
                    _h('Earnings'),
                    _r('Basic salary', v('basic')),
                    _r('Overtime', v('overtime_amount'), extra: v('overtime_hours') > 0 ? ' (${_f0(v('overtime_hours'))} h)' : ''),
                    _r('Bonus', v('bonus')),
                  ])),
                  pw.Container(width: .25 * _mm, color: _grey),
                  pw.Expanded(
                      child: pw.Column(children: [
                    _h('Deductions'),
                    _r('Absence', v('absence_deduction'), extra: v('absent_days') > 0 ? ' (${_f0(v('absent_days'))} d)' : ''),
                    _r('Advance deducted', v('advance_deduction')),
                    _r('Penalty', v('penalty')),
                  ])),
                ]),
              ),
              pw.Row(children: [
                pw.Expanded(child: _t('Total', earn)),
                pw.Container(width: .25 * _mm, height: 5 * _mm, color: _grey),
                pw.Expanded(child: _t('Total', ded))
              ]),
            ])),
          ),
          pw.SizedBox(height: 2 * _mm),
          _box(pw.Container(
              height: 8 * _mm,
              alignment: pw.Alignment.centerLeft,
              padding: pw.EdgeInsets.symmetric(horizontal: 2.4 * _mm),
              child: pw.Text('Remarks:', style: const pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xFF555555))))),
        ]),
      ),
      pw.SizedBox(width: 3 * _mm),
      pw.Expanded(
        flex: 10,
        child: pw.Column(children: [
          pw.Expanded(child: _net('Net pay (${p['pay_method'] == 'bank' ? 'bank' : 'cash in envelope'})', v('net'), '${_f0(earn)} − ${_f0(ded)}')),
          if (after != null && prev != null) ...[
            pw.SizedBox(height: 2 * _mm),
            _box(pw.Column(children: [
              _h('Advance account'),
              pw.SizedBox(height: 4.5 * _mm, child: pw.Column(children: [_r('Previous due', prev)])),
              pw.SizedBox(height: 4.5 * _mm, child: pw.Column(children: [_r('Deducted now', v('advance_deduction'))])),
              _t('Still due', after),
            ])),
          ],
        ]),
      ),
    ]);
  }

  return pw.Page(
    pageFormat: PdfPageFormat(225 * _mm, 115 * _mm),
    margin: pw.EdgeInsets.fromLTRB(13 * _mm, 8 * _mm, 13 * _mm, 9 * _mm),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('ShRiAh Group', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.Column(children: [_k('Pay slip'), pw.Text(slipMonthLabel('${p['month']}'), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold))]),
        pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [_k('Pay date'), pw.Text(payDateLabel('${p['month']}'), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold))]),
      ]),
      pw.SizedBox(height: 2 * _mm),
      ...grid,
      _box(pw.Row(children: [
        pw.Expanded(
            child: pw.Padding(
                padding: pw.EdgeInsets.symmetric(horizontal: 2.4 * _mm, vertical: 1.2 * _mm),
                child: pw.RichText(
                    text: pw.TextSpan(children: [
                  pw.TextSpan(text: 'EMPLOYEE ', style: const pw.TextStyle(fontSize: 6.5)),
                  pw.TextSpan(text: '${p['employee_name']}', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold))
                ])))),
        pw.Container(width: .25 * _mm, height: 6 * _mm, color: _grey),
        pw.Expanded(
            child: pw.Padding(
                padding: pw.EdgeInsets.symmetric(horizontal: 2.4 * _mm, vertical: 1.2 * _mm),
                child: pw.RichText(
                    text: pw.TextSpan(children: [
                  pw.TextSpan(text: 'IQAMA NO. ', style: const pw.TextStyle(fontSize: 6.5)),
                  pw.TextSpan(text: '${p['iqama'] ?? '-'}', style: const pw.TextStyle(fontSize: 9.5))
                ])))),
      ])),
      pw.SizedBox(height: 2 * _mm),
      pw.Expanded(child: body),
      if (manual) ...[
        pw.SizedBox(height: 2 * _mm),
        _box(pw.Container(
            height: 8 * _mm,
            alignment: pw.Alignment.centerLeft,
            padding: pw.EdgeInsets.symmetric(horizontal: 2.4 * _mm),
            child: pw.Text('Remarks:', style: const pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xFF555555))))),
      ],
      pw.SizedBox(height: 3 * _mm),
      pw.Row(children: [
        for (final s in ['Employee signature', 'Manager signature']) ...[
          if (s.startsWith('M')) pw.SizedBox(width: 20 * _mm),
          pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Container(height: .25 * _mm, color: PdfColors.black),
            pw.SizedBox(height: .8 * _mm),
            pw.Text(s, style: const pw.TextStyle(fontSize: 6.5, color: PdfColor.fromInt(0xFF555555)))
          ])),
        ],
      ]),
    ]),
  );
}

/// Pending slips get advance_due_after from employee_advance_balance (same rule as the web).
Future<List<Map<String, dynamic>>> withAdvanceDue(List<Map<String, dynamic>> list) async {
  final ids = list.map((r) => r['employee_id']).whereType<String>().toSet().toList();
  if (ids.isEmpty) return list;
  final bal = <String, double>{};
  try {
    for (final b in rows(await db.rpc('employee_advance_balance', params: {'_ids': ids}))) {
      bal['${b['employee_id']}'] = toNum(b['balance']).toDouble();
    }
  } catch (e, st) {
    logError('payslip advance balance', e, st);
    toast('Could not load advance balances — "Advance due" on these slips may show 0. Check the connection and try again.', error: true);
  }
  return [
    for (final r in list)
      if (r['advance_due_after'] != null)
        r
      else
        {...r, 'advance_due_after': advanceDueAfter(bal['${r['employee_id']}'] ?? 0, '${r['status']}', toNum(r['advance_deduction']))},
  ];
}

Future<void> sharePayslips(List<Map<String, dynamic>> slips, List<Map<String, dynamic>> shops, String fileName) async {
  if (slips.isEmpty) return;
  final f = await buildPdfPages(fileName, [for (final s in slips) _slipPage(slipRow(s), shops)]);
  await shareFile(f, text: 'Pay slips');
}

// ---------- manual pay summary ----------
Map<String, num> _calc(Map r) {
  final totalDue = toNum(r['thisDue']) + toNum(r['oldDue']);
  final still = ((totalDue - toNum(r['deducted'])) * 100).round() / 100;
  final cash = ((toNum(r['salary']) + toNum(r['ot']) + toNum(r['bonus']) - toNum(r['deducted'])) * 100).round() / 100;
  return {'totalDue': totalDue, 'still': still < 0 ? 0 : still, 'cash': cash};
}

Future<void> shareManualSummaryPdf(List<Map<String, dynamic>> list, String month) async {
  num s(String k) => list.fold<num>(0, (a, r) => a + toNum(r[k]));
  num sc(String k) => list.fold<num>(0, (a, r) => a + _calc(r)[k]!);
  final body = [
    for (var i = 0; i < list.length; i++)
      () {
        final r = list[i], c = _calc(r);
        return [
          '${i + 1}',
          '${r['name']}',
          '${r['shop']}',
          '${r['iqama']}',
          _f(toNum(r['salary'])),
          _f(toNum(r['ot'])),
          _f(toNum(r['bonus'])),
          _f(c['totalDue']!),
          _f(toNum(r['deducted'])),
          _f(c['still']!),
          _f(c['cash']!),
          ''
        ];
      }(),
    [
      '',
      'TOTAL (${list.length})',
      '',
      '',
      _f(s('salary')),
      _f(s('ot')),
      _f(s('bonus')),
      _f(sc('totalDue')),
      _f(s('deducted')),
      _f(sc('still')),
      _f(sc('cash')),
      ''
    ],
  ];
  final f = await buildPdf(
      'pay-summary-${month.substring(0, 7)}.pdf',
      [
        ptext('ShRiAh Group — Pay summary', size: 13, bold: true),
        ptext('${slipMonthLabel(month)} · Pay date ${payDateLabel(month)}', size: 10),
        pw.SizedBox(height: 8),
        pdfTable(['#', 'Employee', 'Shop', 'Iqama', 'Salary', 'Overtime', 'Bonus', 'Total due', 'Deducted', 'Still due', 'Cash in envelope', 'Signature'], body,
            right: {4, 5, 6, 7, 8, 9, 10}, widths: {0: .4, 1: 2, 2: 1.4, 3: 1.2, 11: 1.8}),
      ],
      landscape: true,
      footer: 'ShRiAh Group · Pay summary');
  await shareFile(f, text: 'Pay summary');
}

Future<void> shareManualSummaryXlsx(List<Map<String, dynamic>> list, String month) async {
  num s(String k) => list.fold<num>(0, (a, r) => a + toNum(r[k]));
  num sc(String k) => list.fold<num>(0, (a, r) => a + _calc(r)[k]!);
  await shareExcel('pay-summary-${month.substring(0, 7)}.xlsx', {
    slipMonthLabel(month): [
      ['#', 'Employee', 'Shop', 'Iqama', 'Salary', 'Overtime', 'Bonus', 'This month due', 'Old due', 'Total due', 'Deducted', 'Still due', 'Cash in envelope'],
      for (var i = 0; i < list.length; i++)
        () {
          final r = list[i], c = _calc(r);
          return <Object?>[
            i + 1,
            r['name'],
            r['shop'],
            r['iqama'],
            toNum(r['salary']),
            toNum(r['ot']),
            toNum(r['bonus']),
            toNum(r['thisDue']),
            toNum(r['oldDue']),
            c['totalDue'],
            toNum(r['deducted']),
            c['still'],
            c['cash']
          ];
        }(),
      [
        '',
        'TOTAL (${list.length})',
        '',
        '',
        s('salary'),
        s('ot'),
        s('bonus'),
        s('thisDue'),
        s('oldDue'),
        sc('totalDue'),
        s('deducted'),
        sc('still'),
        sc('cash')
      ],
    ],
  });
}
