import 'dart:convert';
import 'package:jaspr/server.dart';
import 'package:jaspr/dom.dart';
import 'app.dart';
import 'utils/server_env.dart';

void main() {
  Jaspr.initializeApp();
  final String appCheckSiteKey =
      getServerEnvVar('APP_CHECK_RECAPTCHA_SITE_KEY') ?? '';
  final String appCheckProvider =
      getServerEnvVar('APP_CHECK_PROVIDER') ?? 'recaptcha_enterprise';
  final String appCheckConfigJson = jsonEncode({
    'siteKey': appCheckSiteKey,
    'provider': appCheckProvider,
    'isTokenAutoRefreshEnabled': true,
  });

  runApp(Document(
    title: 'bqopd',
    // Sets <base href="/"> which is required for the Jaspr Router to parse URLs correctly
    base: '/',
    head: [
      meta(
        name: 'viewport',
        content:
            'width=device-width, initial-scale=1.0, interactive-widget=resizes-content',
      ),
      link(href: 'favicon.ico', rel: 'icon', attributes: {'type': 'image/x-icon'}),
      link(href: 'favicon-32x32.png', rel: 'icon', attributes: {'type': 'image/png', 'sizes': '32x32'}),
      link(href: 'favicon-16x16.png', rel: 'icon', attributes: {'type': 'image/png', 'sizes': '16x16'}),
      link(href: 'apple-touch-icon.png', rel: 'apple-touch-icon', attributes: {'sizes': '180x180'}),
      link(href: 'styles.css', rel: 'stylesheet'),
      link(href: 'https://fonts.googleapis.com/css2?family=Material+Symbols+Outlined:opsz,wght,FILL,GRAD@20..48,100..700,0..1,-50..200', rel: 'stylesheet'),
      // Google Fonts Preconnect and Stylesheet for Anton, Arimo, and JetBrains Mono
      link(href: 'https://fonts.googleapis.com', rel: 'preconnect'),
      link(href: 'https://fonts.gstatic.com', rel: 'preconnect', attributes: {'crossorigin': ''}),
      link(href: 'https://fonts.googleapis.com/css2?family=Anton&family=Arimo:ital,wght@0,400..700;1,400..700&family=JetBrains+Mono:ital,wght@0,400..700;1,400..700&display=swap', rel: 'stylesheet'),
      // Force Google Autocomplete dropdown layer on top of premium manila modals
      RawText('''
        <style>
          .pac-container {
            z-index: 20000 !important;
            border-radius: 8px !important;
            box-shadow: 0 4px 12px rgba(0,0,0,0.15) !important;
            border: 1px solid #eee !important;
            font-family: 'Arimo', sans-serif !important;
          }
        </style>
      '''),
      // Core Firebase SDK Compat libraries (Storage, Functions & Google Maps Places are lazy-loaded on demand)
      script(src: 'https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js'),
      script(src: 'https://www.gstatic.com/firebasejs/10.12.2/firebase-app-check-compat.js'),
      script(src: 'https://www.gstatic.com/firebasejs/10.12.2/firebase-auth-compat.js'),
      script(src: 'https://www.gstatic.com/firebasejs/10.12.2/firebase-firestore-compat.js'),
      // Initialize Firebase and assign configuration directly to window namespace
      RawText('''
        <script>
          window.firebaseConfig = {
            apiKey: "AIzaSyAKrrl8l8A-3RDzaI04qgp99-vpeMLMR_g",
            authDomain: "bqopd-9ce06.firebaseapp.com",
            projectId: "bqopd-9ce06",
            storageBucket: "bqopd-9ce06.appspot.com",
            messagingSenderId: "17060476719",
            appId: "1:17060476719:web:9c7e201c50938561e2d3da",
            measurementId: "G-83CTK9L3NR"
          };
          window.bqopdAppCheckConfig = $appCheckConfigJson;
          if (!firebase.apps.length) {
            firebase.initializeApp(window.firebaseConfig);
          }
          window.db = firebase.firestore();
        </script>
      '''),
      // Pull in central JS initialization script containing lazy SDK loaders & multi-page canvas compilation
      script(src: 'firebase_init.js'),
      // Load Smartphone WebAR Tabletop & 3D .glb inspector engine
      script(src: 'terminal_webar.js'),
      // Load the compiled Dart app so it takes over from the pre-rendered shell
      script(src: 'main.dart.js', defer: true),
    ],
    body: App(),
  ));
}