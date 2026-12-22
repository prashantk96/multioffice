import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';
import '../errors/app_exceptions.dart';

/// Structured representation for Office360 Word documents supporting
/// DOCX, Markdown, HTML, TXT, RTF, and PDF export.
class OfficeDocument {
  String title;
  String content; // Markdown-flavored rich text source
  String fontFamily;
  double fontSize;
  bool isLandscape;
  double marginPt;
  String headerText;
  String footerText;
  bool showPageNumbers;
  final List<String> importWarnings;

  OfficeDocument({
    required this.title,
    required this.content,
    this.fontFamily = 'Sans',
    this.fontSize = 12,
    this.isLandscape = false,
    this.marginPt = 42,
    this.headerText = '',
    this.footerText = 'Office360',
    this.showPageNumbers = true,
    List<String>? importWarnings,
  }) : importWarnings = importWarnings ?? [];

  int get wordCount {
    final t = content.trim();
    if (t.isEmpty) return 0;
    return t.split(RegExp(r'\s+')).length;
  }

  int get charCount => content.length;
}

abstract final class DocumentEngine {
  /// Exports an [OfficeDocument] to a clean OOXML `.docx` archive preserving
  /// headings, bold/italic/underline/strikethrough runs, lists, and page breaks.
  static Uint8List exportDocx(OfficeDocument doc) {
    final archive = Archive();

    archive.addFile(
      ArchiveFile.bytes(
        '[Content_Types].xml',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
          '</Types>',
        ),
      ),
    );
    archive.addFile(
      ArchiveFile.bytes(
        '_rels/.rels',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
          '</Relationships>',
        ),
      ),
    );

    final bodyXml = StringBuffer();
    for (final rawLine in doc.content.split('\n')) {
      if (rawLine.trim() == '---PAGEBREAK---') {
        bodyXml.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
        continue;
      }
      if (rawLine.startsWith('# ')) {
        bodyXml.write(
          '<w:p><w:pPr><w:spacing w:after="160"/></w:pPr>'
          '<w:r><w:rPr><w:b/><w:sz w:val="40"/></w:rPr>'
          '<w:t xml:space="preserve">${_xmlEsc(rawLine.substring(2))}</w:t></w:r></w:p>',
        );
      } else if (rawLine.startsWith('## ')) {
        bodyXml.write(
          '<w:p><w:pPr><w:spacing w:after="120"/></w:pPr>'
          '<w:r><w:rPr><w:b/><w:sz w:val="32"/></w:rPr>'
          '<w:t xml:space="preserve">${_xmlEsc(rawLine.substring(3))}</w:t></w:r></w:p>',
        );
      } else if (rawLine.startsWith('- ') || rawLine.startsWith('* ')) {
        bodyXml.write(
          '<w:p><w:pPr><w:ind w:left="360"/></w:pPr>'
          '<w:r><w:t xml:space="preserve">- </w:t></w:r>'
          '${_inlineRunsToDocx(rawLine.substring(2), doc.fontSize)}</w:p>',
        );
      } else {
        bodyXml.write(
          '<w:p>${_inlineRunsToDocx(rawLine, doc.fontSize)}</w:p>',
        );
      }
    }

    final widthTwips = doc.isLandscape ? 16838 : 11906;
    final heightTwips = doc.isLandscape ? 11906 : 16838;
    final orientAttr = doc.isLandscape ? ' w:orient="landscape"' : '';

    archive.addFile(
      ArchiveFile.bytes(
        'word/document.xml',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:body>$bodyXml'
          '<w:sectPr><w:pgSz w:w="$widthTwips" w:h="$heightTwips"$orientAttr/></w:sectPr>'
          '</w:body></w:document>',
        ),
      ),
    );

    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// Parses an OOXML `.docx` archive and records warnings for complex elements
  /// that cannot be losslessly round-tripped in the lightweight editor.
  static OfficeDocument importDocx(Uint8List bytes, {String title = 'Document'}) {
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw InvalidFileException('Invalid DOCX archive.', cause: e);
    }

    final docFile = archive.findFile('word/document.xml');
    if (docFile == null) {
      throw const InvalidFileException('Missing word/document.xml inside DOCX.');
    }

    final warnings = <String>[];
    if (archive.files.any((f) => f.name.startsWith('word/media/'))) {
      warnings.add('Embedded images were detected and omitted from plain editing.');
    }
    if (archive.files.any((f) => f.name.contains('vbaProject'))) {
      warnings.add('Macros detected and safely ignored.');
    }

    final xml = XmlDocument.parse(utf8.decode(docFile.content, allowMalformed: true));
    final lines = <String>[];

    for (final p in xml.findAllElements('w:p')) {
      final hasPageBreak =
          p.findAllElements('w:br').any((b) => b.getAttribute('w:type') == 'page');
      if (hasPageBreak) {
        lines.add('---PAGEBREAK---');
        continue;
      }

      final sb = StringBuffer();
      var isHeading = false;
      for (final r in p.findAllElements('w:r')) {
        final rPr = r.getElement('w:rPr');
        final bold = rPr?.getElement('w:b') != null;
        final italic = rPr?.getElement('w:i') != null;
        final sz = int.tryParse(rPr?.getElement('w:sz')?.getAttribute('w:val') ?? '');
        if (sz != null && sz >= 36) isHeading = true;

        final text = r.findAllElements('w:t').map((t) => t.innerText).join();
        if (text.isEmpty) continue;
        if (bold && !isHeading) {
          sb.write('**$text**');
        } else if (italic) {
          sb.write('*$text*');
        } else {
          sb.write(text);
        }
      }
      final line = sb.toString();
      lines.add(isHeading && line.isNotEmpty ? '# $line' : line);
    }

    return OfficeDocument(
      title: title,
      content: lines.join('\n'),
      importWarnings: warnings,
    );
  }

  static String exportHtml(OfficeDocument doc) {
    final sb = StringBuffer()
      ..writeln('<!DOCTYPE html><html><head><meta charset="utf-8">')
      ..writeln('<title>${_xmlEsc(doc.title)}</title>')
      ..writeln(
        '<style>body{font-family:sans-serif;max-width:820px;margin:2rem auto;padding:0 1rem;line-height:1.6;}h1,h2{color:#1e3a8a;}blockquote{border-left:3px solid #cbd5e1;padding-left:1rem;color:#475569;}</style>',
      )
      ..writeln('</head><body>');
    for (final line in doc.content.split('\n')) {
      if (line.trim() == '---PAGEBREAK---') {
        sb.writeln('<hr style="page-break-after:always;">');
      } else if (line.startsWith('# ')) {
        sb.writeln('<h1>${_inlineMarkdownToHtml(line.substring(2))}</h1>');
      } else if (line.startsWith('## ')) {
        sb.writeln('<h2>${_inlineMarkdownToHtml(line.substring(3))}</h2>');
      } else if (line.startsWith('### ')) {
        sb.writeln('<h3>${_inlineMarkdownToHtml(line.substring(4))}</h3>');
      } else if (line.startsWith('> ')) {
        sb.writeln('<blockquote>${_inlineMarkdownToHtml(line.substring(2))}</blockquote>');
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        sb.writeln('<p>&bull; ${_inlineMarkdownToHtml(line.substring(2))}</p>');
      } else if (line.trim().isEmpty) {
        sb.writeln('<br/>');
      } else {
        sb.writeln('<p>${_inlineMarkdownToHtml(line)}</p>');
      }
    }
    sb.writeln('</body></html>');
    return sb.toString();
  }

  static String importHtml(String html) {
    return html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(p|div|h1|h2|h3|li|tr)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<h1[^>]*>', caseSensitive: false), '# ')
        .replaceAll(RegExp(r'<h2[^>]*>', caseSensitive: false), '## ')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ')
        .trim();
  }

  static String exportRtf(OfficeDocument doc) {
    final escaped = doc.content
        .replaceAll('\\', '\\\\')
        .replaceAll('{', '\\{')
        .replaceAll('}', '\\}')
        .replaceAll('\n', '\\par\n');
    return '{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Helvetica;}}\\fs${(doc.fontSize * 2).round()}\n$escaped\n}';
  }

  static Future<Uint8List> exportPdf(OfficeDocument doc) async {
    final baseFormat =
        doc.isLandscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
    final pdfDoc = pw.Document(title: doc.title, creator: 'Office360');

    final sections = doc.content.split('---PAGEBREAK---');
    for (var s = 0; s < sections.length; s++) {
      final lines = sections[s].split('\n');
      pdfDoc.addPage(
        pw.MultiPage(
          pageFormat: baseFormat,
          margin: pw.EdgeInsets.all(doc.marginPt),
          header: doc.headerText.trim().isEmpty
              ? null
              : (_) => pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 8),
                    child: pw.Text(
                      doc.headerText,
                      style: const pw.TextStyle(
                        fontSize: 9,
                        color: PdfColors.grey600,
                      ),
                    ),
                  ),
          footer: (ctx) => pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                doc.footerText,
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
              ),
              if (doc.showPageNumbers)
                pw.Text(
                  'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey600,
                  ),
                ),
            ],
          ),
          build: (_) => lines.map((line) {
            if (line.startsWith('# ')) {
              return pw.Padding(
                padding: const pw.EdgeInsets.only(top: 10, bottom: 6),
                child: pw.Text(
                  line.substring(2),
                  style: pw.TextStyle(
                    fontSize: doc.fontSize + 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.indigo900,
                  ),
                ),
              );
            }
            if (line.startsWith('## ')) {
              return pw.Padding(
                padding: const pw.EdgeInsets.only(top: 8, bottom: 4),
                child: pw.Text(
                  line.substring(3),
                  style: pw.TextStyle(
                    fontSize: doc.fontSize + 4,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.indigo800,
                  ),
                ),
              );
            }
            if (line.startsWith('- ') || line.startsWith('* ')) {
              return pw.Padding(
                padding: const pw.EdgeInsets.only(left: 14, bottom: 3),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('-  ', style: pw.TextStyle(fontSize: doc.fontSize)),
                    pw.Expanded(
                      child: pw.Text(
                        _stripInlineMarkers(line.substring(2)),
                        style: pw.TextStyle(fontSize: doc.fontSize),
                      ),
                    ),
                  ],
                ),
              );
            }
            if (line.startsWith('> ')) {
              return pw.Container(
                margin: const pw.EdgeInsets.symmetric(vertical: 4),
                padding: const pw.EdgeInsets.only(left: 10),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    left: pw.BorderSide(color: PdfColors.grey400, width: 2),
                  ),
                ),
                child: pw.Text(
                  _stripInlineMarkers(line.substring(2)),
                  style: pw.TextStyle(
                    fontSize: doc.fontSize,
                    fontStyle: pw.FontStyle.italic,
                    color: PdfColors.grey700,
                  ),
                ),
              );
            }
            return pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Text(
                line.isEmpty ? ' ' : _stripInlineMarkers(line),
                style: pw.TextStyle(fontSize: doc.fontSize, lineSpacing: 2.5),
              ),
            );
          }).toList(),
        ),
      );
    }

    return pdfDoc.save();
  }

  static String _inlineRunsToDocx(String line, double fontSizePt) {
    final szVal = (fontSizePt * 2).round();
    final sb = StringBuffer();
    final pattern = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*|__(.+?)__|~~(.+?)~~');
    var idx = 0;
    for (final m in pattern.allMatches(line)) {
      if (m.start > idx) {
        final plain = line.substring(idx, m.start);
        sb.write(
          '<w:r><w:rPr><w:sz w:val="$szVal"/></w:rPr><w:t xml:space="preserve">${_xmlEsc(plain)}</w:t></w:r>',
        );
      }
      if (m.group(1) != null) {
        sb.write(
          '<w:r><w:rPr><w:b/><w:sz w:val="$szVal"/></w:rPr><w:t xml:space="preserve">${_xmlEsc(m.group(1)!)}</w:t></w:r>',
        );
      } else if (m.group(2) != null) {
        sb.write(
          '<w:r><w:rPr><w:i/><w:sz w:val="$szVal"/></w:rPr><w:t xml:space="preserve">${_xmlEsc(m.group(2)!)}</w:t></w:r>',
        );
      } else if (m.group(3) != null) {
        sb.write(
          '<w:r><w:rPr><w:u w:val="single"/><w:sz w:val="$szVal"/></w:rPr><w:t xml:space="preserve">${_xmlEsc(m.group(3)!)}</w:t></w:r>',
        );
      } else if (m.group(4) != null) {
        sb.write(
          '<w:r><w:rPr><w:strike/><w:sz w:val="$szVal"/></w:rPr><w:t xml:space="preserve">${_xmlEsc(m.group(4)!)}</w:t></w:r>',
        );
      }
      idx = m.end;
    }
    if (idx < line.length) {
      sb.write(
        '<w:r><w:rPr><w:sz w:val="$szVal"/></w:rPr><w:t xml:space="preserve">${_xmlEsc(line.substring(idx))}</w:t></w:r>',
      );
    }
    return sb.toString();
  }

  static String _inlineMarkdownToHtml(String text) {
    return _xmlEsc(text)
        .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<strong>${m.group(1)}</strong>')
        .replaceAllMapped(RegExp(r'\*(.+?)\*'), (m) => '<em>${m.group(1)}</em>')
        .replaceAllMapped(RegExp(r'__(.+?)__'), (m) => '<u>${m.group(1)}</u>')
        .replaceAllMapped(RegExp(r'~~(.+?)~~'), (m) => '<del>${m.group(1)}</del>');
  }

  static String _stripInlineMarkers(String s) => s
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll('~~', '')
      .replaceAll('*', '');

  static String _xmlEsc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// Ready-to-use Word document templates.
  static List<(String id, String name, OfficeDocument Function() build)>
      get templates => [
            (
              'resume',
              'Resume / CV',
              () => OfficeDocument(
                    title: 'Resume',
                    content: '''# Full Name
Email: you@example.com | Phone: +91 98765 43210 | City, India

## Summary
Results-driven professional with experience delivering scalable software and cross-functional projects.

## Experience
**Senior Developer** - Company Name (2023 - Present)
- Led architecture and delivery of mobile and web applications.
- Improved performance and reliability across production releases.

## Education
- Bachelor of Technology (B.Tech) - University Name

## Skills
- Flutter, Dart, Clean Architecture, REST APIs, Git, SQL''',
                  ),
            ),
            (
              'letter',
              'Business Letter',
              () => OfficeDocument(
                    title: 'Business_Letter',
                    content: '''# Company Name
Address Line 1, City, State - PIN

Date: 22 December 2026

To,
Recipient Name
Organization Name

## Subject: Proposal / Official Communication

Dear Sir / Madam,

We are pleased to share our update regarding the upcoming collaboration. Please find the relevant details outlined below.

- Key milestone 1
- Key milestone 2

Thank you for your time and continued partnership.

Sincerely,
**Your Name**
Designation''',
                  ),
            ),
            (
              'invoice',
              'Invoice Draft',
              () => OfficeDocument(
                    title: 'Invoice_Draft',
                    content: '''# TAX INVOICE
Invoice No: INV-2026-001 | Date: 22 Dec 2026

## Billed To
Customer Name
Address / GSTIN

## Items
- Consulting Services (Qty: 1) - INR 10,000.00
- Design & Delivery (Qty: 1) - INR 5,000.00

## Totals
- Subtotal: INR 15,000.00
- GST (18%): INR 2,700.00
- **Grand Total: INR 17,700.00**

Thank you for your business!''',
                  ),
            ),
            (
              'application',
              'Leave / Formal Application',
              () => OfficeDocument(
                    title: 'Formal_Application',
                    content: '''# Formal Application

Date: 22 December 2026

To,
The Manager / Principal
Organization Name

## Subject: Request for Leave / Approval

Respected Sir / Madam,

I am writing to respectfully request approval for [reason] from [Start Date] to [End Date]. I will ensure all pending tasks are completed prior to my absence.

Kindly consider my request.

Yours faithfully,
**Your Name**
Department / ID''',
                  ),
            ),
            (
              'report',
              'Project Report',
              () => OfficeDocument(
                    title: 'Project_Report',
                    content: '''# Quarterly Project Report

## Executive Summary
Overview of objectives, deliverables, and key outcomes achieved during the quarter.

## Milestones Completed
- Phase 1 core architecture and offline utilities
- Automated test suite and CI static analysis

---PAGEBREAK---

## Next Steps & Risks
- Upcoming Phase 2 productivity release
- Resource and timeline mitigation plan''',
                  ),
            ),
            (
              'agreement',
              'Simple Agreement',
              () => OfficeDocument(
                    title: 'Service_Agreement',
                    content: '''# Service Agreement

This Agreement is made on 22 December 2026 between **Party A** and **Party B**.

## 1. Scope of Work
Party B agrees to deliver the agreed services in accordance with mutually approved specifications.

## 2. Payment Terms
Compensation shall be settled within 15 days of invoice submission.

## 3. Confidentiality
Both parties agree to keep proprietary information strictly confidential.

Signatures:
- Party A: _____________________
- Party B: _____________________''',
                  ),
            ),
            (
              'minutes',
              'Meeting Minutes',
              () => OfficeDocument(
                    title: 'Meeting_Minutes',
                    content: '''# Meeting Minutes

Date: 22 December 2026 | Time: 10:00 AM
Attendees: Team Lead, Product, Engineering

## Agenda
- Sprint progress review
- Release checklist sign-off

## Decisions Made
- Approved offline-first release scope
- Scheduled QA testing window

## Action Items
- Owner A: Finalize documentation
- Owner B: Complete regression tests''',
                  ),
            ),
          ];
}
