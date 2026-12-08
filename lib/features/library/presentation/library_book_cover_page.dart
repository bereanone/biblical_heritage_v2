import 'dart:io';
import 'package:flutter/material.dart';

class LibraryBookCoverArtwork extends StatelessWidget {
  const LibraryBookCoverArtwork({
    super.key,
    required this.path,
    required this.title,
  });
  final String path, title;
  @override
  Widget build(BuildContext context) {
    Widget missing(BuildContext context, Object error, StackTrace? stack) =>
        Center(
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
        );
    return path.startsWith('assets/')
        ? Image.asset(
            path,
            fit: BoxFit.contain,
            semanticLabel: '$title cover',
            errorBuilder: missing,
          )
        : Image.file(
            File(path),
            fit: BoxFit.contain,
            semanticLabel: '$title cover',
            errorBuilder: missing,
          );
  }
}
