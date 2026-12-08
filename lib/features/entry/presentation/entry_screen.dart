import '../../journal/presentation/journal_screen.dart';
import '../../library/presentation/optional_content_actions.dart';
import 'package:flutter/material.dart';

import 'study_bible_about_dialog.dart';
import '../../../core/theme/app_theme_mode.dart';
import '../../library/presentation/set_up_my_library_invitation.dart';
import '../../partners/data/ministry_enrollment_service.dart';
import '../../partners/data/ministry_profile.dart';
import '../../partners/presentation/ministry_welcome_screen.dart';
import '../../reader/presentation/bible_explorer_screen.dart';
import '../../utilities/presentation/utilities_screen.dart';
import '../../utilities/presentation/elibrary_download_indicator.dart';

class EntryScreen extends StatefulWidget {
  const EntryScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
  });

  final AppThemeMode themeMode;
  final ValueChanged<AppThemeMode> onThemeChanged;

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  @override
  void initState() {
    super.initState();
    MinistryEnrollmentService.instance.state.addListener(_ministryChanged);
    // Runs after the first frame so the Bible Explorer/Utilities buttons
    // are already interactive underneath; a dismissed (not explicitly
    // skipped) invitation never blocks using the Bible.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowSetUpMyLibraryInvitation(context);
    });
  }

  void _ministryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    MinistryEnrollmentService.instance.state.removeListener(_ministryChanged);
    super.dispose();
  }

  void _openUtilities() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UtilitiesScreen(
          themeMode: widget.themeMode,
          onThemeChanged: widget.onThemeChanged,
        ),
      ),
    );
  }

  void _handleThemeSelected(AppThemeMode mode) {
    widget.onThemeChanged(mode);
  }

  Future<void> _showAboutDialog() => showStudyBibleAboutDialog(context);

  void _enterApp() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BibleExplorerScreen(
          themeMode: widget.themeMode,
          onThemeChanged: widget.onThemeChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final partner =
        MinistryEnrollmentService.instance.state.value?.displayProfile;
    if (partner != null && partner.id != MinistryProfile.biblicalHeritage.id) {
      return MinistryWelcomeScreen(
        profile: partner,
        onExplore: _enterApp,
        onUtilities: _openUtilities,
        onAbout: _showAboutDialog,
      );
    }
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSepiaTheme = widget.themeMode == AppThemeMode.sepia;
    final logoAsset = isSepiaTheme
        ? 'assets/icons/Logo2.png'
        : 'assets/icons/GoldLogo.png';

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxHeight < 760 || constraints.maxWidth < 760;
            final logoHeight = compact ? 170.0 : 200.0;
            final titleSize = compact ? 34.0 : 40.0;
            final quoteSize = compact ? 16.0 : 18.0;

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      children: [
                        const ELibraryDownloadIndicator(),
                        const OptionalContentActions(),
                        Align(
                          alignment: Alignment.topRight,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              PopupMenuButton<AppThemeMode>(
                                tooltip: 'Choose theme',
                                initialValue: widget.themeMode,
                                onSelected: _handleThemeSelected,
                                itemBuilder: (context) => const [
                                  PopupMenuItem<AppThemeMode>(
                                    value: AppThemeMode.sepia,
                                    child: Text('Sepia'),
                                  ),
                                  PopupMenuItem<AppThemeMode>(
                                    value: AppThemeMode.night,
                                    child: Text('Night'),
                                  ),
                                ],
                                padding: EdgeInsets.zero,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    'aA',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                      fontFamily: 'Roboto',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Choose theme',
                                style: TextStyle(
                                  fontSize: 16,
                                  color: colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Image.asset(
                          logoAsset,
                          height: logoHeight,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Biblical Heritage #StudyBible',
                          style: TextStyle(
                            fontFamily: 'PlayfairDisplay',
                            fontSize: titleSize,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                            letterSpacing: 1.2,
                            height: 1.1,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: Column(
                            children: [
                              Text(
                                '"But sanctify the Lord God in your hearts: and be ready always to give an answer to every man that asketh you a reason of the hope that is in you with meekness and fear:"',
                                style: TextStyle(
                                  fontFamily: 'NotoSerif',
                                  fontStyle: FontStyle.italic,
                                  fontSize: quoteSize,
                                  color: colorScheme.onSurface,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                '1 Peter 3:15 (KJV)',
                                style: TextStyle(
                                  fontFamily: 'NotoSerif',
                                  fontSize: 16,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surface.withValues(
                                alpha: 0.55,
                              ),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: colorScheme.primary.withValues(
                                  alpha: 0.28,
                                ),
                              ),
                            ),
                            child: Text(
                              'A shareable KJV study Bible for personal and group study with highlights, tags, and interlinear tools.',
                              style: TextStyle(
                                fontFamily: 'NotoSerif',
                                fontSize: 15,
                                color: colorScheme.onSurface.withValues(
                                  alpha: 0.92,
                                ),
                                height: 1.3,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: Column(
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 18,
                                          ),
                                        ),
                                        onPressed: _enterApp,
                                        child: const Text('Bible Explorer'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 18,
                                          ),
                                        ),
                                        onPressed: () =>
                                            JournalScreen.open(context),
                                        icon: const Icon(Icons.edit_note),
                                        label: const Text('Journal'),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 32,
                                      vertical: 12,
                                    ),
                                    textStyle: const TextStyle(fontSize: 16),
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => UtilitiesScreen(
                                          themeMode: widget.themeMode,
                                          onThemeChanged: widget.onThemeChanged,
                                        ),
                                      ),
                                    );
                                  },
                                  child: const Text('Utilities'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              textStyle: const TextStyle(fontSize: 12),
                            ),
                            onPressed: _showAboutDialog,
                            child: const Text('About'),
                          ),
                          const SizedBox(height: 14),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
