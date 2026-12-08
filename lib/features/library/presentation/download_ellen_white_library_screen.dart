import 'package:flutter/widgets.dart';

import '../../utilities/presentation/elibrary_setup_screen.dart';

class DownloadEllenWhiteLibraryScreen extends StatelessWidget {
  const DownloadEllenWhiteLibraryScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const ELibrarySetupScreen(selectAllEpubsInitially: true);
}
