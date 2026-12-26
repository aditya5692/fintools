// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

String? readLocalStorage(String key) {
  try {
    return html.window.localStorage[key];
  } catch (_) {
    return null;
  }
}

void writeLocalStorage(String key, String value) {
  try {
    html.window.localStorage[key] = value;
  } catch (_) {
    // Ignore storage quota errors
  }
}

void removeLocalStorage(String key) {
  try {
    html.window.localStorage.remove(key);
  } catch (_) {
    // Ignore storage errors
  }
}

String? readSessionStorage(String key) {
  try {
    return html.window.sessionStorage[key];
  } catch (_) {
    return null;
  }
}

void writeSessionStorage(String key, String value) {
  try {
    html.window.sessionStorage[key] = value;
  } catch (_) {
    // Ignore storage quota errors
  }
}

void removeSessionStorage(String key) {
  try {
    html.window.sessionStorage.remove(key);
  } catch (_) {
    // Ignore storage errors
  }
}

void triggerBrowserDownload(
  Uint8List bytes,
  String filename,
  String mimeType,
) {
  final blob = html.Blob([bytes], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', filename)
    ..style.display = 'none';
  html.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  Future.delayed(
    const Duration(seconds: 2),
    () => html.Url.revokeObjectUrl(url),
  );
}
