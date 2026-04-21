// lib/core/l10n/app_strings.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kLangKey = 'app_language';

// ---------------------------------------------------------------------------
// Provider de langue
// ---------------------------------------------------------------------------

class LanguageNotifier extends AsyncNotifier<Locale> {
  @override
  Future<Locale> build() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_kLangKey);
    if (code == null) return const Locale('__unset__'); // Pas encore choisi
    return Locale(code);
  }

  Future<void> setLanguage(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLangKey, code);
    state = AsyncData(Locale(code));
  }

  bool get needsLanguageSelection =>
      state.valueOrNull?.languageCode == '__unset__';
}

final languageProvider =
    AsyncNotifierProvider<LanguageNotifier, Locale>(LanguageNotifier.new);

// ---------------------------------------------------------------------------
// Strings
// ---------------------------------------------------------------------------

class S {
  final String langCode;
  const S(this.langCode);

  bool get isFr => langCode == 'fr';

  // ── Navigation ────────────────────────────────────────────────────────
  String get photos => isFr ? 'Photos' : 'Photos';
  String get albums => isFr ? 'Albums' : 'Albums';
  String get settings => isFr ? 'Paramètres' : 'Settings';

  // ── Timeline ──────────────────────────────────────────────────────────
  String get elements => isFr ? 'éléments' : 'items';
  String get loadingLibrary => isFr ? 'Chargement de la médiathèque…' : 'Loading library…';
  String get calculatingExclusions => isFr ? 'Calcul des dossiers exclus…' : 'Computing excluded folders…';
  String get allMediaLoaded => isFr ? 'Tous les médias sont chargés' : 'All media loaded';
  String get cannotLoadLibrary => isFr ? 'Impossible de charger la médiathèque' : 'Cannot load library';
  String slowLoadingWarning(int n) => isFr
      ? 'Le premier chargement peut être plus long car $n dossier${n > 1 ? 's sont exclus' : ' est exclu'}.'
      : 'First load may take longer because $n folder${n > 1 ? 's are' : ' is'} excluded.';
  String get noFilesFound => isFr ? 'Aucun fichier trouvé' : 'No files found';
  String get refresh => isFr ? 'Actualiser' : 'Refresh';
  String get filters => isFr ? 'Filtres' : 'Filters';
  String get libraries => isFr ? 'Bibliothèques' : 'Libraries';
  String get analyzingExcludedFolders => isFr ? 'Analyse des dossiers exclus…' : 'Analyzing excluded folders…';
  String analyzingExcludedFoldersPct(int pct) => isFr ? 'Analyse des dossiers exclus… $pct%' : 'Analyzing excluded folders… $pct%';
  String loadingInProgress(int s) => isFr ? 'Chargement en cours… (${s}s)' : 'Loading… (${s}s)';
  String etaSeconds(int s) => isFr ? 'Encore ~${s}s' : '~${s}s left';
  String etaMinutes(int m, int s) => isFr
      ? 'Encore ~${m}min${s > 0 ? ' ${s}s' : ''}'
      : '~${m}min${s > 0 ? ' ${s}s' : ''} left';

  // ── Albums ────────────────────────────────────────────────────────────
  String get noLibraryFound => isFr ? 'Aucune médiathèque trouvée' : 'No library found';
  String get pinnedFolders => isFr ? 'Épinglés' : 'Pinned';
  String get allFolders => isFr ? 'Tous les dossiers' : 'All folders';
  String get emptyFolder => isFr ? 'Dossier vide' : 'Empty folder';
  String get noSubfolders => isFr ? 'Aucun sous-dossier' : 'No subfolders';
  String pin(String name) => isFr ? 'Épingler "$name"' : 'Pin "$name"';
  String unpin(String name) => isFr ? 'Désépingler "$name"' : 'Unpin "$name"';
  String foldersCount(int n) => isFr
      ? '$n dossier${n > 1 ? 's' : ''}'
      : '$n folder${n > 1 ? 's' : ''}';
  String filesCount(int n) => isFr
      ? '$n fichier${n > 1 ? 's' : ''}'
      : '$n file${n > 1 ? 's' : ''}';
  String foldersSection(int n) => isFr ? 'Dossiers ($n)' : 'Folders ($n)';
  String filesSection(int n) => isFr ? 'Fichiers ($n)' : 'Files ($n)';

  // ── Viewer ────────────────────────────────────────────────────────────
  String get download => isFr ? 'Télécharger' : 'Download';
  String get share => isFr ? 'Partager' : 'Share';
  String get shareError => isFr ? 'Erreur de partage' : 'Share error';
  String downloadSuccess(String name) =>
      isFr ? 'Téléchargé : $name' : 'Downloaded: $name';
  String downloadError(String e) =>
      isFr ? 'Erreur téléchargement : $e' : 'Download error: $e';
  String get cannotPlayVideo =>
      isFr ? 'Impossible de lire cette vidéo' : 'Cannot play this video';
  String get slideshowSpeed => isFr ? 'Vitesse du diaporama' : 'Slideshow speed';
  String get hdrVideo => isFr ? 'Vidéo HDR' : 'HDR Video';
  String get hdrNotAvailable => isFr
      ? 'Le transcodage HDR n\'est pas disponible pour l\'instant.\nLa lecture en qualité Originale est disponible.'
      : 'HDR transcoding is not available yet.\nPlayback in Original quality is available.';
  String get playOriginal => isFr ? 'Lire en Original' : 'Play in Original';
  String get videoQuality => isFr ? 'Qualité vidéo' : 'Video quality';
  String get fileAlreadyOnDevice => isFr ? '✅ Ce fichier est déjà sur votre appareil' : '✅ This file is already on your device';
  String savedToDownloadsNamed(String name, String ext) =>
      isFr ? '✅ Sauvegardé dans Téléchargements/$name$ext' : '✅ Saved to Downloads/$name$ext';
  String get savedToDownloads => isFr ? '✅ Sauvegardé dans Téléchargements' : '✅ Saved to Downloads';
  String downloadErrorMsg(String e) => isFr ? '❌ Erreur : $e' : '❌ Error: $e';
  String shareErrorMsg(String e) => isFr ? 'Erreur partage : $e' : 'Share error: $e';

  // ── Settings ──────────────────────────────────────────────────────────
  String get server => isFr ? 'Serveur' : 'Server';
  String get url => 'URL';
  String get user => isFr ? 'Utilisateur' : 'User';
  String get device => isFr ? 'Appareil' : 'Device';
  String get application => isFr ? 'Application' : 'Application';
  String get version => isFr ? 'Version' : 'Version';
  String get account => isFr ? 'Compte' : 'Account';
  String get logout => isFr ? 'Se déconnecter' : 'Log out';
  String get logoutConfirmTitle =>
      isFr ? 'Se déconnecter ?' : 'Log out?';
  String get logoutConfirmBody => isFr
      ? 'Tu devras rentrer à nouveau les informations de connexion.'
      : 'You will need to enter your credentials again.';
  String get cancel => isFr ? 'Annuler' : 'Cancel';
  String get confirm => isFr ? 'Confirmer' : 'Confirm';
  String get language => isFr ? 'Langue' : 'Language';
  String get excludedFolders =>
      isFr ? 'Dossiers exclus' : 'Excluded folders';
  String get allFoldersIncluded =>
      isFr ? 'Tous les dossiers sont inclus' : 'All folders included';
  String excludedCount(int n) => isFr
      ? '$n dossier${n > 1 ? 's exclus' : ' exclu'}'
      : '$n folder${n > 1 ? 's excluded' : ' excluded'}';
  String get resetExclusions =>
      isFr ? 'Réinitialiser les exclusions' : 'Reset exclusions';
  String get resetExclusionsTitle =>
      isFr ? 'Réinitialiser les exclusions ?' : 'Reset exclusions?';
  String get resetExclusionsBody => isFr
      ? 'Tous les dossiers exclus seront réincorporés dans la timeline.'
      : 'All excluded folders will be included in the timeline again.';
  String get reset => isFr ? 'Réinitialiser' : 'Reset';
  String get timeline => 'Timeline';
  String get folders => isFr ? 'Dossiers' : 'Folders';

  // ── Login ─────────────────────────────────────────────────────────────
  String get loginSubtitle => isFr
      ? 'Connecte-toi à ton serveur Jellyfin'
      : 'Connect to your Jellyfin server';
  String get serverUrl => isFr ? 'URL du serveur' : 'Server URL';
  String get serverUrlHint => 'http://192.168.1.100:8096';
  String get username => isFr ? 'Identifiant' : 'Username';
  String get password => isFr ? 'Mot de passe' : 'Password';
  String get connect => isFr ? 'Se connecter' : 'Connect';
  String get fieldRequired => isFr ? 'Champ requis' : 'Required field';
  String get mustStartWithHttp =>
      isFr ? 'Doit commencer par http://' : 'Must start with http://';
  String get wrongCredentials =>
      isFr ? 'Identifiants incorrects' : 'Wrong credentials';
  String get serverNotFound =>
      isFr ? 'Serveur introuvable — vérifie l\'URL' : 'Server not found — check the URL';
  String get timeout =>
      isFr ? 'Délai dépassé — serveur injoignable' : 'Timeout — server unreachable';

  // ── Exclusion ────────────────────────────────────────────────────────
  String get excludedFromTimeline =>
      isFr ? 'Exclu de la timeline' : 'Excluded from timeline';
  String get containsExcluded =>
      isFr ? 'Contient des dossiers exclus' : 'Contains excluded folders';
  String get exclusionInfo => isFr
      ? 'Désactive un dossier pour l\'exclure de la timeline. '
          'L\'exclusion s\'applique à tous ses sous-dossiers. '
          'Navigue avec la flèche pour affiner.'
      : 'Disable a folder to exclude it from the timeline. '
          'Exclusion applies to all subfolders. '
          'Use the arrow to browse deeper.';
  String get exclusionInfoShort => isFr
      ? 'Désactive un dossier pour l\'exclure de la timeline. → pour voir les sous-dossiers.'
      : 'Disable a folder to exclude it from the timeline. → to browse subfolders.';
  String get cloudFolders => isFr ? 'DOSSIERS CLOUD' : 'CLOUD FOLDERS';
  String get localFolders => isFr ? 'DOSSIERS LOCAUX' : 'LOCAL FOLDERS';
  String get excluded => isFr ? 'Exclu' : 'Excluded';
  String get partiallyExcluded => isFr ? 'Partiellement exclu' : 'Partially excluded';
  String get localStorage => isFr ? 'Stockage local' : 'Local storage';
  String get allExcluded => isFr ? 'Tous exclus' : 'All excluded';
  String get noMediaFoldersFound => isFr
      ? 'Aucun dossier média trouvé (Pictures, Downloads, Desktop).'
      : 'No media folders found (Pictures, Downloads, Desktop).';

  // ── Filtre ────────────────────────────────────────────────────────────
  String get showAll => isFr ? 'Tout afficher' : 'Show all';
  String get photosOnly => isFr ? 'Photos seulement' : 'Photos only';
  String get videosOnly => isFr ? 'Vidéos seulement' : 'Videos only';
  String get mediaType => isFr ? 'TYPE DE MÉDIA' : 'MEDIA TYPE';

  // ── Recherche ─────────────────────────────────────────────────────────
  String get searchHint =>
      isFr ? 'Rechercher des photos, vidéos…' : 'Search photos, videos…';
  String get searchPrompt =>
      isFr ? 'Tape au moins 2 caractères' : 'Type at least 2 characters';
  String searchResults(int n) => isFr
      ? '$n résultat${n > 1 ? 's' : ''}'
      : '$n result${n > 1 ? 's' : ''}';
  String noResults(String q) =>
      isFr ? 'Aucun résultat pour "$q"' : 'No results for "$q"';

  // ── Langue ────────────────────────────────────────────────────────────
  String get chooseLanguage =>
      isFr ? 'Choisir la langue' : 'Choose language';
  String get chooseLanguageSubtitle => isFr
      ? 'Tu pourras la modifier dans les paramètres.'
      : 'You can change it later in settings.';
  static const String french = 'Français';
  static const String english = 'English';

  // ── Favoris ──────────────────────────────────────────────────────────
  String get favorites => isFr ? 'Favoris' : 'Favorites';
  String get noFavorites => isFr
      ? 'Aucun favori — appuie sur ♥ dans le viewer'
      : 'No favorites yet — tap ♥ in the viewer';

  // ── Carte ────────────────────────────────────────────────────────────
  String get map => isFr ? 'Carte' : 'Map';
  String get noGpsItems => isFr
      ? 'Aucune photo avec coordonnées GPS'
      : 'No photos with GPS coordinates';

  // ── Diaporama ─────────────────────────────────────────────────────────
  String get slideshowSlow => isFr ? 'Lent (5s)' : 'Slow (5s)';
  String get slideshowMedium => isFr ? 'Normal (3s)' : 'Normal (3s)';
  String get slideshowFast => isFr ? 'Rapide (1s)' : 'Fast (1s)';

  // ── Albums ────────────────────────────────────────────────────────────
  String get sort => isFr ? 'Trier' : 'Sort';
  String get sortByName => isFr ? 'Par nom' : 'By name';
  String get sortByDate => isFr ? 'Par date' : 'By date';

  // ── Support Discord ──────────────────────────────────────────────────
  String get support => isFr ? 'Support' : 'Support';
  String get supportSubtitle => isFr
      ? 'Ton message sera transmis à notre équipe via Discord. Aucun email requis.'
      : 'Your message will be sent to our team via Discord. No email required.';
  String get supportError => isFr
      ? 'Erreur lors de l\'envoi. Vérifie ta connexion et réessaie.'
      : 'Error sending. Check your connection and try again.';
  String get supportAnonymousNote => isFr
      ? '💡 Le pseudo est optionnel. Aucun email ni compte requis.'
      : '💡 Nickname is optional. No email or account required.';
  String get ticketCategory => isFr ? 'Catégorie' : 'Category';
  String get ticketBug => isFr ? 'Bug' : 'Bug';
  String get ticketQuestion => isFr ? 'Question' : 'Question';
  String get ticketSuggestion => isFr ? 'Suggestion' : 'Suggestion';
  String get ticketOther => isFr ? 'Autre' : 'Other';
  String get ticketDescription => isFr ? 'Ton message' : 'Your message';
  String get pseudo => isFr ? 'Pseudo (optionnel)' : 'Nickname (optional)';
  String get pseudoHint => isFr ? 'Comment t\'appeler ?' : 'What should we call you?';
  String get messageHint => isFr
      ? 'Décris ton problème ou ta question…'
      : 'Describe your issue or question…';
  String get sendTicket => isFr ? 'Envoyer' : 'Send';
  String get sending => isFr ? 'Envoi…' : 'Sending…';
  String get ticketSent => isFr ? 'Message envoyé !' : 'Message sent!';
  String get ticketSentSubtitle => isFr
      ? 'Ton message est arrivé dans notre Discord. Merci pour ton retour !'
      : 'Your message arrived in our Discord. Thanks for your feedback!';
  String get close => isFr ? 'Fermer' : 'Close';
  String get contactSupport => isFr ? 'Contacter le support' : 'Contact support';
  String get openTicket => isFr ? 'Envoyer un message' : 'Send a message';
  String get joinDiscord => isFr ? 'Rejoindre le Discord' : 'Join our Discord';

  // ── Upload ────────────────────────────────────────────────────────────
  String get uploadToServer => isFr ? 'Importer vers le serveur' : 'Import to server';
  String get uploadPreparing => isFr ? 'Préparation…' : 'Preparing…';
  String get uploadDone => isFr ? 'Importation terminée' : 'Import complete';
  String uploading(int done, int total) =>
      isFr ? 'Import $done / $total' : 'Uploading $done / $total';
  String uploadSuccess(int n) =>
      isFr ? '$n fichier${n > 1 ? 's importés' : ' importé'}' : '$n file${n > 1 ? 's imported' : ' imported'}';
  String uploadPartial(int done, int errors) =>
      isFr ? '$done importé${done > 1 ? 's' : ''}, $errors erreur${errors > 1 ? 's' : ''}' : '$done imported, $errors error${errors > 1 ? 's' : ''}';
  String get uploadRefreshNote => isFr
      ? 'Jellyfin scannera les nouveaux fichiers dans quelques instants.'
      : 'Jellyfin will scan new files in a moment.';
  String get importSelected =>
      isFr ? 'Importer vers le serveur' : 'Import to server';
  String get localOnly => isFr ? 'Téléphone seul.' : 'Phone only.';
  String get noLocalPhotosSelected =>
      isFr ? 'Aucune photo locale sélectionnée' : 'No local photos selected';
  String get uploadExplanation => isFr
      ? 'Pour importer des photos vers le serveur, fais un appui long sur des photos de ton téléphone (marquées 📱) dans la timeline.'
      : 'To import photos to the server, long-press on photos from your phone (marked 📱) in the timeline.';
  String get largeFilesWarning => isFr
      ? 'Les fichiers volumineux (vidéos, RAW) peuvent prendre plusieurs minutes.'
      : 'Large files (videos, RAW) may take several minutes.';
  String get importHere => isFr ? 'Importer ici' : 'Import here';
  String get importInThisFolder => isFr ? 'Importer dans ce dossier' : 'Import to this folder';
  String importFileCount(int n) => isFr
      ? '${n == 1 ? '1 fichier sera importé' : '$n fichiers seront importés'}'
      : '${n == 1 ? '1 file will be imported' : '$n files will be imported'}';
  String get defaultFolderPlugin => isFr
      ? '→ Dossier par défaut (configuré dans le plugin)'
      : '→ Default folder (configured in the plugin)';
  String get deleteAfterImport =>
      isFr ? 'Supprimer définitivement du téléphone' : 'Permanently delete from device';
  String get afterSuccessfulImport =>
      isFr ? 'après import réussi' : 'after successful import';
  String get import => isFr ? 'Importer' : 'Import';
  String get savedFilesInDownloads => isFr ? '✅ Sauvegardé dans Téléchargements' : '✅ Saved to Downloads';
  String savedNFilesInDownloads(int n) => isFr
      ? '✅ $n fichier${n > 1 ? 's' : ''} sauvegardé${n > 1 ? 's' : ''} dans Téléchargements'
      : '✅ $n file${n > 1 ? 's' : ''} saved to Downloads';
  String get noFilesDownloaded => isFr ? '❌ Aucun fichier téléchargé' : '❌ No files downloaded';

  // ── Sync ──────────────────────────────────────────────────────────────
  String get synchronization => isFr ? 'Synchronisation' : 'Synchronization';
  String get syncSubtitle =>
      isFr ? 'Importer les photos locales vers le serveur' : 'Import local photos to server';
  String get syncExplanation => isFr
      ? 'Importe automatiquement toutes les photos et vidéos de ton téléphone prises après la date sélectionnée vers ton serveur Jellyfin.'
      : 'Automatically imports all photos and videos taken after the selected date to your Jellyfin server.';
  String get importFrom => isFr ? 'Importer depuis le :' : 'Import from:';
  String get pickDate => isFr ? 'Choisir une date' : 'Pick a date';
  String get pickDateHelpText => isFr ? 'Importer les photos depuis...' : 'Import photos from...';
  String get destinationFolder => isFr ? 'Dossier de destination :' : 'Destination folder:';
  String get defaultFolderHint =>
      isFr ? 'Dossier par défaut (configuré dans le plugin)' : 'Default folder (configured in plugin)';
  String get syncFoldersHint => isFr
      ? '💡 Seuls les fichiers des dossiers locaux non exclus seront synchronisés. Paramètres → Dossiers exclus.'
      : '💡 Only files from non-excluded local folders will be synced. Settings → Excluded folders.';
  String get startSync => isFr ? 'Lancer la synchronisation' : 'Start synchronization';
  String importSuccessCount(int n) => isFr
      ? '$n fichier${n > 1 ? 's' : ''} importé${n > 1 ? 's' : ''} avec succès'
      : '$n file${n > 1 ? 's' : ''} imported successfully';
  String deleteFromDeviceSubtitle(int n) => isFr
      ? 'Les $n fichier${n > 1 ? 's' : ''} importés seront supprimés définitivement du téléphone.'
      : 'The $n imported file${n > 1 ? 's' : ''} will be permanently deleted from your device.';
  String get importErrorsInfo => isFr
      ? 'Des erreurs se sont produites lors de l\'import. Rejoins notre Discord pour obtenir de l\'aide :'
      : 'Some errors occurred during import. Join our Discord for help:';
  String get retry => isFr ? 'Réessayer' : 'Retry';
  String get trashAndClose => isFr ? 'Mettre en corbeille et fermer' : 'Trash and close';
  String get nothingToSync => isFr ? 'Aucun fichier à synchroniser' : 'Nothing to sync';
  String get nothingToSyncSubtitle => isFr
      ? 'Tous les fichiers de la période sélectionnée\nont déjà été importés, ou aucun fichier ne correspond.'
      : 'All files from the selected period\nhave already been imported, or no files match.';
  String get changePeriod => isFr ? 'Modifier la période' : 'Change period';
  String get syncHere => isFr ? 'Sync ici' : 'Sync here';
  String get syncInThisFolder => isFr ? 'Sync dans ce dossier' : 'Sync in this folder';

  // ── Erreurs réseau / plugin ──────────────────────────────────────────
  String get cannotListFolder =>
      isFr ? 'Impossible de lister ce dossier.' : 'Cannot list this folder.';
  String pluginNotInstalled(int code) => isFr
      ? 'Plugin JellyPics non installé ou non configuré (code $code).'
      : 'JellyPics plugin not installed or not configured (code $code).';
  String pluginNotConfigured(int code) => isFr
      ? 'Plugin JellyPics non configuré ($code).'
      : 'JellyPics plugin not configured ($code).';
  String networkErrorMsg(String e) => isFr ? 'Erreur réseau: $e' : 'Network error: $e';
  String errorMsg(String e) => isFr ? 'Erreur: $e' : 'Error: $e';
  String errorColon(String e) => isFr ? 'Erreur : $e' : 'Error: $e';
  String get unknownError => isFr ? 'Erreur inconnue' : 'Unknown error';

  // ── Sélection ────────────────────────────────────────────────────────
  String selectedCount(int n) => isFr
      ? '$n sélectionné${n > 1 ? 's' : ''}'
      : '$n selected';
  String get selectAll => isFr ? 'Tout' : 'All';
  String get none => isFr ? 'Aucun' : 'None';
}

// Provider pratique pour accéder aux strings depuis n'importe quel widget
final stringsProvider = Provider<S>((ref) {
  final locale = ref.watch(languageProvider).valueOrNull;
  final code = (locale?.languageCode == '__unset__' || locale == null)
      ? 'fr'
      : locale.languageCode;
  return S(code);
});
