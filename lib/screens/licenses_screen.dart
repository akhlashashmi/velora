import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../widgets/app_page.dart';

class _PackageLicenses {
  const _PackageLicenses({required this.name, required this.paragraphs});

  final String name;
  final List<List<LicenseParagraph>> paragraphs;

  int get count => paragraphs.length;
}

/// Velora-themed Open-Source Licenses screen using the app's grouped Material
/// obsidian surface style instead of Flutter's default unstyled license page.
class LicensesScreen extends StatefulWidget {
  const LicensesScreen({super.key});

  @override
  State<LicensesScreen> createState() => _LicensesScreenState();
}

class _LicensesScreenState extends State<LicensesScreen> {
  late final Future<List<_PackageLicenses>> _licensesFuture;

  @override
  void initState() {
    super.initState();
    _licensesFuture = _loadLicenses();
  }

  Future<List<_PackageLicenses>> _loadLicenses() async {
    final byPackage = <String, List<List<LicenseParagraph>>>{};
    await for (final entry in LicenseRegistry.licenses) {
      final paragraphs = entry.paragraphs.toList(growable: false);
      for (final pkg in entry.packages) {
        byPackage.putIfAbsent(pkg, () => []).add(paragraphs);
      }
    }
    final sortedNames = byPackage.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [
      for (final name in sortedNames)
        _PackageLicenses(name: name, paragraphs: byPackage[name]!),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return AppPage(
      title: 'Licenses',
      body: FutureBuilder<List<_PackageLicenses>>(
        future: _licensesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: colors.accent,
              ),
            );
          }
          final packages = snapshot.data ?? const <_PackageLicenses>[];
          if (packages.isEmpty) {
            return const PageMessage(
              icon: Icons.description_outlined,
              title: 'No licenses found',
              message: 'Open-source license notices will appear here.',
            );
          }

          return ListView(
            physics: const ClampingScrollPhysics(),
            padding: AppPage.contentPadding,
            children: [
              Material(
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: colors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < packages.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 18,
                          endIndent: 18,
                          color: colors.border.withValues(alpha: 0.55),
                        ),
                      _LicensePackageRow(
                        package: packages[i],
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => _PackageLicenseDetailScreen(
                                package: packages[i],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LicensePackageRow extends StatelessWidget {
  const _LicensePackageRow({required this.package, required this.onTap});

  final _PackageLicenses package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final countLabel = package.count == 1
        ? '1 license'
        : '${package.count} licenses';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    package.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: colors.label.copyWith(fontSize: 14.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    countLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: colors.supporting.copyWith(fontSize: 12.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: colors.muted.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}

class _PackageLicenseDetailScreen extends StatelessWidget {
  const _PackageLicenseDetailScreen({required this.package});

  final _PackageLicenses package;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return AppPage(
      title: package.name,
      body: ListView.separated(
        physics: const ClampingScrollPhysics(),
        padding: AppPage.contentPadding,
        itemCount: package.paragraphs.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final paragraphs = package.paragraphs[index];
          return Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: colors.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var p = 0; p < paragraphs.length; p++) ...[
                    if (p > 0) const SizedBox(height: 10),
                    Padding(
                      padding: EdgeInsets.only(
                        left: paragraphs[p].indent > 0
                            ? (paragraphs[p].indent * 14.0).clamp(0, 42)
                            : 0,
                      ),
                      child: Text(
                        paragraphs[p].text,
                        textAlign:
                            paragraphs[p].indent ==
                                LicenseParagraph.centeredIndent
                            ? TextAlign.center
                            : TextAlign.start,
                        style: GoogleFonts.inter(
                          fontSize: 12.8,
                          height: 1.55,
                          color: colors.text.withValues(alpha: 0.88),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
