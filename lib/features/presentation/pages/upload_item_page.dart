import 'package:find_it/features/presentation/pages/report_page.dart';
import 'package:flutter/material.dart';

// Legacy route kept to avoid breaking old navigation paths.
class UploadItemPage extends StatelessWidget {
  const UploadItemPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const ReportPage();
  }
}
