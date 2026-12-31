if (typeof window.firebaseConfig === 'undefined') {
  window.firebaseConfig = {
    apiKey: "AIzaSyAKrrl8l8A-3RDzaI04qgp99-vpeMLMR_g",
    authDomain: "bqopd-9ce06.firebaseapp.com",
    projectId: "bqopd-9ce06",
    storageBucket: "bqopd-9ce06.appspot.com",
    messagingSenderId: "17060476719",
    appId: "1:17060476719:web:9c7e201c50938561e2d3da",
    measurementId: "G-83CTK9L3NR"
  };
}

if (!firebase.apps.length) {
  firebase.initializeApp(window.firebaseConfig);
}

(function initFirebaseAppCheck() {
  if (typeof window === 'undefined' || typeof firebase === 'undefined') return;
  if (window.__bqopdAppCheckInitialized) return;
  var cfg = window.bqopdAppCheckConfig || {};
  var siteKey = (cfg.siteKey || '').trim();
  if (!siteKey) return;
  if (typeof firebase.appCheck !== 'function') return;

  function activateAppCheck() {
    if (window.__bqopdAppCheckInitialized || !document.body) return;
    try {
      var host = (window.location && window.location.hostname) || '';
      if (host === 'localhost' || host === '127.0.0.1') {
        var storedDebug = null;
        try {
          storedDebug = window.localStorage && window.localStorage.getItem('bqopd_appcheck_debug_token');
        } catch (_) {}
        if (storedDebug) {
          self.FIREBASE_APPCHECK_DEBUG_TOKEN = storedDebug === 'true' ? true : storedDebug;
        }
      }

      var providerName = (cfg.provider || 'recaptcha_enterprise').toLowerCase();
      var autoRefresh = cfg.isTokenAutoRefreshEnabled !== false;
      var providerOrKey = siteKey;
      if (
        providerName === 'recaptcha_enterprise' &&
        firebase.appCheck.ReCaptchaEnterpriseProvider
      ) {
        providerOrKey = new firebase.appCheck.ReCaptchaEnterpriseProvider(siteKey);
      } else if (
        providerName === 'recaptcha_v3' &&
        firebase.appCheck.ReCaptchaV3Provider
      ) {
        providerOrKey = new firebase.appCheck.ReCaptchaV3Provider(siteKey);
      }

      firebase.appCheck().activate(providerOrKey, autoRefresh);
      window.__bqopdAppCheckInitialized = true;
    } catch (err) {
      console.warn('[AppCheck] Activation warning:', err);
    }
  }

  function scheduleActivate() {
    setTimeout(activateAppCheck, 50);
  }

  window.ensureAppCheckReady = function() {
    if (window.__bqopdAppCheckReadyDone) return Promise.resolve();
    if (window.__bqopdAppCheckReadyPromise) return window.__bqopdAppCheckReadyPromise;

    window.__bqopdAppCheckReadyPromise = new Promise(function(resolve) {
      function runWhenDomReady() {
        activateAppCheck();
        if (!window.__bqopdAppCheckInitialized) {
          window.__bqopdAppCheckReadyDone = true;
          resolve();
          return;
        }
        var settled = false;
        function finish() {
          if (settled) return;
          settled = true;
          window.__bqopdAppCheckReadyDone = true;
          resolve();
        }
        var timer = setTimeout(finish, 3000);
        try {
          firebase.appCheck().getToken(false)
            .then(function() { clearTimeout(timer); finish(); })
            .catch(function() { clearTimeout(timer); finish(); });
        } catch (_) {
          clearTimeout(timer);
          finish();
        }
      }

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', function() {
          setTimeout(runWhenDomReady, 0);
        }, { once: true });
      } else {
        setTimeout(runWhenDomReady, 0);
      }
    });

    return window.__bqopdAppCheckReadyPromise;
  };

  // Wait until after DOMContentLoaded (which fires strictly after deferred
  // `main.dart.js` finishes Jaspr's initial `document.body` hydration cleanup,
  // preventing Jaspr from deleting App Check's hidden reCAPTCHA container div).
  if (document.readyState === 'complete') {
    scheduleActivate();
  } else if (document.readyState === 'interactive') {
    scheduleActivate();
    window.addEventListener('load', activateAppCheck, { once: true });
  } else {
    document.addEventListener('DOMContentLoaded', scheduleActivate, { once: true });
    window.addEventListener('load', activateAppCheck, { once: true });
  }
})();

if (typeof window !== 'undefined' && typeof window.ensureAppCheckReady !== 'function') {
  window.ensureAppCheckReady = function() { return Promise.resolve(); };
}

var db = firebase.firestore();
var storage = (typeof firebase.storage === 'function') ? firebase.storage() : null;
var functions = (typeof firebase.functions === 'function') ? firebase.functions() : null;
if (storage) window.storage = storage;
if (functions) window.functions = functions;

// Optional opt-in local Firebase Emulator Suite hook for localhost testing:
// Run `localStorage.setItem('bqopd_use_emulators', 'true')` in DevTools on localhost.
(function initLocalEmulatorsIfOptedIn() {
  if (typeof window === 'undefined' || typeof firebase === 'undefined') return;
  var host = (window.location && window.location.hostname) || '';
  if (host !== 'localhost' && host !== '127.0.0.1') return;
  var useEmulators = false;
  try {
    useEmulators = window.localStorage && window.localStorage.getItem('bqopd_use_emulators') === 'true';
  } catch (_) {}
  if (!useEmulators || window.__bqopdEmulatorsConnected) return;
  window.__bqopdEmulatorsConnected = true;

  try {
    if (db && typeof db.useEmulator === 'function') {
      db.useEmulator('127.0.0.1', 8088);
    }
    if (typeof firebase.auth === 'function') {
      var authInst = firebase.auth();
      if (authInst && typeof authInst.useEmulator === 'function') {
        authInst.useEmulator('http://127.0.0.1:9099');
      }
    }
    if (storage && typeof storage.useEmulator === 'function') {
      storage.useEmulator('127.0.0.1', 9199);
    }
    if (functions && typeof functions.useEmulator === 'function') {
      functions.useEmulator('127.0.0.1', 5001);
    }
    console.info('[bqopd] Connected Firebase Web SDK to local Emulator Suite.');
  } catch (err) {
    console.warn('[bqopd] Emulator Suite connection warning:', err);
  }
})();

var _lazyScriptPromises = {};
function _loadExternalScriptOnce(id, src) {
  if (_lazyScriptPromises[id]) return _lazyScriptPromises[id];
  var existing = document.getElementById(id) || document.querySelector('script[src="' + src + '"]');
  if (existing && existing.getAttribute('data-loaded') === 'true') {
    return Promise.resolve();
  }
  _lazyScriptPromises[id] = new Promise(function(resolve, reject) {
    var script = existing || document.createElement('script');
    script.id = id;
    script.async = true;
    var savedDefine = window.define;
    try { window.define = undefined; } catch (_) {}
    function restoreDefine() {
      if (savedDefine !== undefined) {
        try { window.define = savedDefine; } catch (_) {}
      }
    }
    script.onload = function() {
      restoreDefine();
      script.setAttribute('data-loaded', 'true');
      resolve();
    };
    script.onerror = function(err) {
      restoreDefine();
      delete _lazyScriptPromises[id];
      if (script.parentNode) script.parentNode.removeChild(script);
      reject(new Error('Failed to lazy-load script: ' + src));
    };
    if (!existing) {
      script.src = src;
      (document.head || document.documentElement).appendChild(script);
    }
  });
  return _lazyScriptPromises[id];
}

window.ensureFirebaseStorage = function() {
  if (storage) return Promise.resolve(storage);
  if (typeof firebase !== 'undefined' && typeof firebase.storage === 'function') {
    storage = firebase.storage();
    if (window.__bqopdEmulatorsConnected && typeof storage.useEmulator === 'function') {
      try { storage.useEmulator('127.0.0.1', 9199); } catch (_) {}
    }
    window.storage = storage;
    return Promise.resolve(storage);
  }
  return _loadExternalScriptOnce(
    'lazy-firebase-storage-sdk',
    'https://www.gstatic.com/firebasejs/10.12.2/firebase-storage-compat.js'
  ).then(function() {
    storage = firebase.storage();
    if (window.__bqopdEmulatorsConnected && typeof storage.useEmulator === 'function') {
      try { storage.useEmulator('127.0.0.1', 9199); } catch (_) {}
    }
    window.storage = storage;
    return storage;
  });
};

window.ensureFirebaseFunctions = function() {
  if (functions) return Promise.resolve(functions);
  if (typeof firebase !== 'undefined' && typeof firebase.functions === 'function') {
    functions = firebase.functions();
    if (window.__bqopdEmulatorsConnected && typeof functions.useEmulator === 'function') {
      try { functions.useEmulator('127.0.0.1', 5001); } catch (_) {}
    }
    window.functions = functions;
    return Promise.resolve(functions);
  }
  return _loadExternalScriptOnce(
    'lazy-firebase-functions-sdk',
    'https://www.gstatic.com/firebasejs/10.12.2/firebase-functions-compat.js'
  ).then(function() {
    functions = firebase.functions();
    if (window.__bqopdEmulatorsConnected && typeof functions.useEmulator === 'function') {
      try { functions.useEmulator('127.0.0.1', 5001); } catch (_) {}
    }
    window.functions = functions;
    return functions;
  });
};

var _bqopdAnalyticsPromise = null;
window.ensureFirebaseAnalytics = function() {
  if (window.analytics) return Promise.resolve(window.analytics);
  if (typeof window === 'undefined' || typeof firebase === 'undefined') {
    return Promise.resolve(null);
  }
  var host = (window.location && window.location.hostname) || '';
  if (host === 'localhost' || host === '127.0.0.1') {
    return Promise.resolve(null);
  }
  if (!window.firebaseConfig || !window.firebaseConfig.measurementId) {
    return Promise.resolve(null);
  }
  if (typeof firebase.analytics === 'function') {
    try {
      window.analytics = firebase.analytics();
      return Promise.resolve(window.analytics);
    } catch (_) {
      return Promise.resolve(null);
    }
  }
  if (_bqopdAnalyticsPromise) return _bqopdAnalyticsPromise;
  _bqopdAnalyticsPromise = _loadExternalScriptOnce(
    'lazy-firebase-analytics-sdk',
    'https://www.gstatic.com/firebasejs/10.12.2/firebase-analytics-compat.js'
  ).then(function() {
    if (typeof firebase.analytics === 'function') {
      window.analytics = firebase.analytics();
      return window.analytics;
    }
    return null;
  }).catch(function() {
    return null;
  });
  return _bqopdAnalyticsPromise;
};

window.logAnalyticsEvent = function(eventName, paramsJson) {
  if (!eventName) return;
  window.ensureFirebaseAnalytics().then(function(ga) {
    if (!ga || typeof ga.logEvent !== 'function') return;
    var params = {};
    if (typeof paramsJson === 'string' && paramsJson.trim()) {
      try {
        params = JSON.parse(paramsJson);
      } catch (_) {}
    } else if (paramsJson && typeof paramsJson === 'object') {
      params = paramsJson;
    }
    try {
      ga.logEvent(eventName, params);
    } catch (_) {}
  });
};

(function initObservabilityAndAnalytics() {
  if (typeof window === 'undefined') return;
  if (window.__bqopdObservabilityInitialized) return;
  window.__bqopdObservabilityInitialized = true;

  var host = (window.location && window.location.hostname) || '';
  var isLocal = (host === 'localhost' || host === '127.0.0.1');
  var lastTrackedPath = (window.location.pathname || '/') + (window.location.search || '');
  var navTimer = null;

  function trackCurrentRoute() {
    if (isLocal) return;
    if (navTimer) clearTimeout(navTimer);
    navTimer = setTimeout(function() {
      var nextPath = (window.location.pathname || '/') + (window.location.search || '');
      if (nextPath === lastTrackedPath) return;
      lastTrackedPath = nextPath;
      window.ensureFirebaseAnalytics().then(function(ga) {
        if (!ga || typeof ga.logEvent !== 'function') return;
        try {
          ga.logEvent('page_view', {
            page_path: nextPath,
            page_location: window.location.href,
            page_title: document.title || 'bqopd'
          });
        } catch (_) {}
      });
    }, 80);
  }

  // Lazy-load Firebase Analytics after first render so it never blocks hydration
  function bootAnalytics() {
    if (isLocal) return;
    setTimeout(function() {
      window.ensureFirebaseAnalytics();
    }, 150);
  }

  if (document.readyState === 'complete') {
    bootAnalytics();
  } else {
    window.addEventListener('load', bootAnalytics, { once: true });
  }

  // Track Jaspr SPA navigations via History API & popstate
  if (window.history && typeof window.history.pushState === 'function') {
    var origPush = window.history.pushState;
    window.history.pushState = function() {
      var res = origPush.apply(this, arguments);
      trackCurrentRoute();
      return res;
    };
  }
  if (window.history && typeof window.history.replaceState === 'function') {
    var origReplace = window.history.replaceState;
    window.history.replaceState = function() {
      var res = origReplace.apply(this, arguments);
      trackCurrentRoute();
      return res;
    };
  }
  window.addEventListener('popstate', trackCurrentRoute);

  // Lightweight client-side crash/rejection telemetry (capped at 5 reports/session)
  var reportedErrors = 0;
  var seenErrorKeys = {};
  function reportClientError(kind, rawMessage, source, line, col) {
    if (isLocal || reportedErrors >= 5) return;
    var msg = String(rawMessage || '').trim();
    if (!msg || msg === 'Script error.' || msg.indexOf('ResizeObserver loop') !== -1) {
      return;
    }
    var key = kind + '|' + msg.slice(0, 120);
    if (seenErrorKeys[key]) return;
    seenErrorKeys[key] = true;
    reportedErrors++;

    var description = (kind + ': ' + msg + (source ? (' @ ' + source + ':' + (line || 0) + ':' + (col || 0)) : '')).slice(0, 150);
    window.ensureFirebaseAnalytics().then(function(ga) {
      if (!ga || typeof ga.logEvent !== 'function') return;
      try {
        ga.logEvent('exception', {
          description: description,
          fatal: false
        });
      } catch (_) {}
    });
  }

  window.addEventListener('error', function(evt) {
    if (!evt) return;
    reportClientError(
      'window_error',
      evt.message || (evt.error && evt.error.message),
      evt.filename,
      evt.lineno,
      evt.colno
    );
  });

  window.addEventListener('unhandledrejection', function(evt) {
    if (!evt) return;
    var reason = evt.reason;
    var msg = (reason && reason.message) ? reason.message : String(reason || '');
    reportClientError('unhandled_rejection', msg);
  });
})();

var _googleMapsPromise = null;
window.ensureGoogleMapsPlaces = function() {
  if (typeof google !== 'undefined' && google.maps && google.maps.places && google.maps.Map) {
    return Promise.resolve();
  }
  if (_googleMapsPromise) return _googleMapsPromise;
  var apiKey = (window.firebaseConfig && window.firebaseConfig.apiKey) || 'AIzaSyAKrrl8l8A-3RDzaI04qgp99-vpeMLMR_g';
  var cbName = '__bqopdGoogleMapsReady';
  _googleMapsPromise = new Promise(function(resolve, reject) {
    var settled = false;
    function finish() {
      if (settled) return;
      settled = true;
      resolve();
    }
    window[cbName] = function() {
      if (typeof google !== 'undefined' && google.maps && typeof google.maps.importLibrary === 'function') {
        Promise.all([
          google.maps.importLibrary('maps'),
          google.maps.importLibrary('places'),
          google.maps.importLibrary('geocoding')
        ]).then(finish).catch(finish);
      } else {
        finish();
      }
    };
    var src = 'https://maps.googleapis.com/maps/api/js?key=' + encodeURIComponent(apiKey) +
      '&libraries=places&loading=async&callback=' + cbName;
    var script = document.getElementById('lazy-google-maps-places-sdk');
    if (!script) {
      script = document.createElement('script');
      script.id = 'lazy-google-maps-places-sdk';
      script.src = src;
      script.async = true;
      script.onerror = function() {
        _googleMapsPromise = null;
        if (script.parentNode) script.parentNode.removeChild(script);
        reject(new Error('Failed to lazy-load Google Maps Places SDK'));
      };
      (document.head || document.documentElement).appendChild(script);
    }
  });
  return _googleMapsPromise;
};

function _withLocalAuthPersistence(signInFn) {
  var auth = firebase.auth();
  var localPersistence = (firebase.auth.Auth && firebase.auth.Auth.Persistence && firebase.auth.Auth.Persistence.LOCAL) || 'local';
  var nonePersistence = (firebase.auth.Auth && firebase.auth.Auth.Persistence && firebase.auth.Auth.Persistence.NONE) || 'none';
  var prevUser = auth.currentUser;
  return auth.setPersistence(localPersistence).catch(function(err) {
    console.warn('[auth] Could not restore LOCAL persistence:', err);
  }).then(signInFn).catch(function(err) {
    if (prevUser && prevUser.isAnonymous && auth.currentUser && auth.currentUser.uid === prevUser.uid) {
      return auth.setPersistence(nonePersistence).catch(function() {}).then(function() {
        throw err;
      });
    }
    throw err;
  });
}

window.loginWithFirebase = function(email, password) {
  return _withLocalAuthPersistence(function() {
    return firebase.auth().signInWithEmailAndPassword(email, password);
  });
};

var BQOPD_RESERVED_HANDLES = new Set([
  'login', 'register', 'signup', 'signin', 'logout', 'signout',
  'profile', 'edit-info', 'edit_info', 'reader', 'editor', 'curator',
  'maker', 'publisher', 'terminal', 'home', 'index', 'search',
  'explore', 'discover', 'feed', 'upload', 'create', 'settings',
  'account', 'auth', 'oauth', 'bqopd', 'bqopd2026', 'admin',
  'administrator', 'root', 'system', 'staff', 'mod', 'moderator',
  'official', 'verified', 'support', 'help', 'contact', 'about',
  'faq', 'privacy', 'privacy-policy', 'terms', 'tos', 'dmca',
  'legal', 'security', 'status', 'api', 'assets', 'static',
  'public', 'web', 'app', 'www', 'mail', 'email', 'noreply',
  'postmaster', 'webmaster', 'robots', 'sitemap', 'favicon',
  'well-known', 'manifest', 'null', 'undefined', 'anonymous',
  'guest', 'me', 'you', 'everyone', 'all'
]);

function _normalizeBqopdHandle(raw, whitespaceToUnderscore) {
  var cleaned = (raw || '').trim().toLowerCase().replace(/^@+/, '');
  if (whitespaceToUnderscore) {
    cleaned = cleaned.replace(/\s+/g, '_');
  }
  return cleaned.replace(/[^a-z0-9_-]/g, '');
}

function _validateBqopdHandle(raw) {
  var clean = _normalizeBqopdHandle(raw, false);
  if (!clean) {
    return { ok: false, clean: '', error: 'Please enter a valid handle (letters, numbers, hyphens, or underscores).' };
  }
  if (clean.length < 3) {
    return { ok: false, clean: clean, error: 'Handle must be at least 3 characters.' };
  }
  if (clean.length > 30) {
    return { ok: false, clean: clean, error: 'Handle must be 30 characters or fewer.' };
  }
  if (!/^[a-z0-9][a-z0-9_-]{1,28}[a-z0-9]$/.test(clean)) {
    return { ok: false, clean: clean, error: 'Handle must start and end with a letter or number.' };
  }
  if (BQOPD_RESERVED_HANDLES.has(clean)) {
    return { ok: false, clean: clean, error: 'Handle @' + clean + ' is reserved. Please choose another.' };
  }
  return { ok: true, clean: clean, error: null };
}

window.registerWithFirebase = function(email, password, username) {
  var cleanEmail = (email || '').trim();
  var handleCheck = _validateBqopdHandle(username);
  if (!handleCheck.ok) {
    return Promise.reject(new Error(handleCheck.error));
  }
  var cleanHandle = handleCheck.clean;
  var shortcodeKey = cleanHandle.toUpperCase();

  // Pre-check handle and shortcode availability before creating the Firebase Auth account
  return Promise.all([
    db.collection('usernames').doc(cleanHandle).get(),
    db.collection('shortcodes').doc(shortcodeKey).get(),
    db.collection('shortcodes').doc(cleanHandle).get()
  ]).then(function(snapshots) {
    if (snapshots[0].exists || snapshots[1].exists || snapshots[2].exists) {
      throw new Error('Username @' + cleanHandle + ' is already taken.');
    }

    return _withLocalAuthPersistence(function() {
      return firebase.auth().createUserWithEmailAndPassword(cleanEmail, password);
    });
  }).then(function(userCredential) {
    var user = userCredential.user;
    var serverNow = firebase.firestore.FieldValue.serverTimestamp();
    var batch = db.batch();

    // 1. Private user account document
    batch.set(db.collection('Users').doc(user.uid), {
      uid: user.uid,
      email: user.email,
      username: cleanHandle,
      firstName: '',
      lastName: '',
      street1: '',
      street2: '',
      city: '',
      state: '',
      zipCode: '',
      country: '',
      addressVisibility: 'private',
      isAddressPublic: false,
      profileType: 'person',
      isBusiness: false,
      isOpenToPublic: false,
      Editor: false,
      bio: '',
      createdAt: serverNow,
      updatedAt: serverNow
    });

    // 2. Lowercase handle lookup document (never store PII like email in public lookup docs)
    batch.set(db.collection('usernames').doc(cleanHandle), {
      uid: user.uid,
      isManaged: false,
      createdAt: serverNow,
      updatedAt: serverNow
    });

    // 3. Public profile document (prevents empty states in ProfilePage, FanzineHeader, and /publisher circulation)
    batch.set(db.collection('profiles').doc(user.uid), {
      uid: user.uid,
      username: cleanHandle,
      displayName: cleanHandle,
      displayNameLower: cleanHandle,
      bio: '',
      photoUrl: '',
      profileType: 'person',
      isBusiness: false,
      isOpenToPublic: false,
      isManaged: false,
      isCurator: false,
      isAdmin: false,
      addressVisibility: 'private',
      isAddressPublic: false,
      followerCount: 0,
      followingCount: 0,
      xHandle: '',
      xHandleHidden: false,
      instagramHandle: '',
      instagramHandleHidden: false,
      githubHandle: '',
      githubHandleHidden: false,
      wikipediaTitle: '',
      wikipediaUrl: '',
      wikipediaHidden: false,
      createdAt: serverNow,
      updatedAt: serverNow
    });

    // 4. Uppercase shortcode registry document (resolves bqopd.com/@handle and bqopd.com/HANDLE)
    batch.set(db.collection('shortcodes').doc(shortcodeKey), {
      type: 'user',
      contentId: user.uid,
      displayCode: cleanHandle,
      createdAt: serverNow
    });

    return batch.commit().then(function() {
      if (user && typeof user.sendEmailVerification === 'function' && !user.emailVerified) {
        user.sendEmailVerification().catch(function(err) {
          console.warn('[Auth] Verification email warning:', err);
        });
      }
    }).catch(function(batchErr) {
      // Roll back the newly created Auth user if the atomic Firestore commit fails
      return user.delete().catch(function() {}).then(function() {
        throw batchErr;
      });
    });
  });
};

window.sendPasswordReset = (email) => firebase.auth().sendPasswordResetEmail((email || '').trim());

window.sendPasswordResetWithFirebase = function(email) {
  var cleanEmail = (email || '').trim();
  if (!cleanEmail) {
    return Promise.reject(new Error('Please enter your email address.'));
  }
  return window.sendPasswordReset(cleanEmail);
};

function _suggestHandleFromUser(user) {
  var candidates = [];
  if (user && typeof user.displayName === 'string' && user.displayName.trim()) {
    candidates.push(_normalizeBqopdHandle(user.displayName, true));
  }
  if (user && typeof user.email === 'string' && user.email.indexOf('@') !== -1) {
    candidates.push(_normalizeBqopdHandle(user.email.split('@')[0], false));
  }
  for (var i = 0; i < candidates.length; i++) {
    var trimmed = candidates[i].replace(/^[_-]+/, '').replace(/[_-]+$/, '');
    if (trimmed.length > 30) {
      trimmed = trimmed.slice(0, 30).replace(/[_-]+$/, '');
    }
    if (_validateBqopdHandle(trimmed).ok) {
      return trimmed;
    }
  }
  return '';
}

function _mapGoogleAuthError(err) {
  var code = (err && err.code) ? String(err.code) : '';
  if (code === 'auth/account-exists-with-different-credential') {
    var emailHint = (err && err.email) ? (' for ' + err.email) : '';
    var friendly = new Error(
      'An account already exists' + emailHint +
      ' using a different sign-in method (such as email & password). Please sign in with your email and password instead.'
    );
    friendly.code = code;
    return friendly;
  }
  return err;
}

async function _resolveGoogleUserProfileState(user) {
  var profileSnap = await db.collection('profiles').doc(user.uid).get();
  var profileData = profileSnap.exists ? (profileSnap.data() || {}) : null;
  var existingUsername = (profileData && typeof profileData.username === 'string')
    ? profileData.username.trim()
    : '';

  if (profileSnap.exists && existingUsername) {
    return {
      status: 'authenticated',
      uid: user.uid,
      needsHandle: false,
      username: existingUsername,
      email: user.email || '',
      displayName: user.displayName || '',
      photoUrl: user.photoURL || ''
    };
  }

  return {
    status: 'needs_handle',
    uid: user.uid,
    needsHandle: true,
    suggestedHandle: _suggestHandleFromUser(user),
    displayName: user.displayName || '',
    photoUrl: user.photoURL || '',
    email: user.email || ''
  };
}

var _pendingGoogleRedirectPromise = (function() {
  try {
    if (typeof firebase !== 'undefined' && typeof firebase.auth === 'function') {
      return firebase.auth().getRedirectResult().catch(function(err) {
        return { __redirectError: err };
      });
    }
  } catch (e) {
    return Promise.resolve({ __redirectError: e });
  }
  return Promise.resolve(null);
})();
var _googleRedirectErrorConsumed = false;

window.signInWithGoogle = async function() {
  var provider = new firebase.auth.GoogleAuthProvider();
  provider.setCustomParameters({ prompt: 'select_account' });
  try {
    var result = await _withLocalAuthPersistence(function() {
      return firebase.auth().signInWithPopup(provider);
    });
    var user = (result && result.user) ? result.user : firebase.auth().currentUser;
    if (!user) {
      throw new Error('Google sign-in did not return a user.');
    }
    return await _resolveGoogleUserProfileState(user);
  } catch (err) {
    var code = (err && err.code) ? String(err.code) : '';
    if (code === 'auth/popup-blocked' || code === 'auth/operation-not-supported-in-this-environment') {
      try {
        await _withLocalAuthPersistence(function() {
          return firebase.auth().signInWithRedirect(provider);
        });
        return {
          status: 'redirecting',
          needsHandle: false
        };
      } catch (redirectErr) {
        throw _mapGoogleAuthError(redirectErr);
      }
    }
    throw _mapGoogleAuthError(err);
  }
};

window.signInWithGoogleFirebase = function() {
  return window.signInWithGoogle().then(function(res) {
    return JSON.stringify(res);
  });
};

window.checkGoogleAuthStatus = async function(consumeError) {
  var redirectRes = null;
  try {
    redirectRes = await _pendingGoogleRedirectPromise;
  } catch (e) {
    redirectRes = { __redirectError: e };
  }

  if (redirectRes && redirectRes.__redirectError && !_googleRedirectErrorConsumed) {
    if (consumeError !== false) {
      _googleRedirectErrorConsumed = true;
    }
    var mappedErr = _mapGoogleAuthError(redirectRes.__redirectError);
    return {
      status: 'error',
      needsHandle: false,
      code: (redirectRes.__redirectError && redirectRes.__redirectError.code) ? String(redirectRes.__redirectError.code) : '',
      error: (mappedErr && mappedErr.message) ? mappedErr.message : String(mappedErr)
    };
  }

  var user = (redirectRes && redirectRes.user) ? redirectRes.user : firebase.auth().currentUser;
  if (!user) {
    return {
      status: 'unauthenticated',
      needsHandle: false
    };
  }

  return await _resolveGoogleUserProfileState(user);
};

window.checkGoogleAuthStatusFirebase = function(consumeError) {
  return window.checkGoogleAuthStatus(consumeError).then(function(res) {
    return JSON.stringify(res);
  });
};

window.claimHandleWithFirebase = function(username, displayName, photoUrl) {
  var user = firebase.auth().currentUser;
  if (!user) {
    return Promise.reject(new Error('You must be signed in to claim a handle.'));
  }

  var handleCheck = _validateBqopdHandle(username);
  if (!handleCheck.ok) {
    return Promise.reject(new Error(handleCheck.error));
  }
  var cleanHandle = handleCheck.clean;

  var shortcodeKey = cleanHandle.toUpperCase();

  return Promise.all([
    db.collection('usernames').doc(cleanHandle).get(),
    db.collection('shortcodes').doc(shortcodeKey).get(),
    db.collection('shortcodes').doc(cleanHandle).get(),
    db.collection('profiles').doc(user.uid).get(),
    db.collection('Users').doc(user.uid).get()
  ]).then(function(snapshots) {
    var usernameSnap = snapshots[0];
    var upperShortSnap = snapshots[1];
    var lowerShortSnap = snapshots[2];
    var existingProfileSnap = snapshots[3];
    var existingUserSnap = snapshots[4];

    if (usernameSnap.exists && usernameSnap.data() && usernameSnap.data().uid !== user.uid) {
      throw new Error('Username @' + cleanHandle + ' is already taken.');
    }
    if (upperShortSnap.exists && upperShortSnap.data() && upperShortSnap.data().contentId !== user.uid) {
      throw new Error('Username @' + cleanHandle + ' is already taken.');
    }
    if (lowerShortSnap.exists && (
      (lowerShortSnap.data() && lowerShortSnap.data().contentId !== user.uid) ||
      !usernameSnap.exists
    )) {
      throw new Error('Username @' + cleanHandle + ' is already taken.');
    }

    var resolvedDisplayName = (displayName && displayName.trim())
      ? displayName.trim()
      : (user.displayName && user.displayName.trim())
        ? user.displayName.trim()
        : cleanHandle;
    var resolvedPhotoUrl = (photoUrl && photoUrl.trim())
      ? photoUrl.trim()
      : (user.photoURL || '');
    var serverNow = firebase.firestore.FieldValue.serverTimestamp();
    var batch = db.batch();

    // 1. Private user account document
    var userPayload = {
      uid: user.uid,
      email: user.email || '',
      username: cleanHandle,
      updatedAt: serverNow
    };
    if (!existingUserSnap.exists) {
      userPayload.firstName = '';
      userPayload.lastName = '';
      userPayload.street1 = '';
      userPayload.street2 = '';
      userPayload.city = '';
      userPayload.state = '';
      userPayload.zipCode = '';
      userPayload.country = '';
      userPayload.addressVisibility = 'private';
      userPayload.isAddressPublic = false;
      userPayload.profileType = 'person';
      userPayload.isBusiness = false;
      userPayload.isOpenToPublic = false;
      userPayload.Editor = false;
      userPayload.bio = '';
      userPayload.createdAt = serverNow;
    }
    batch.set(db.collection('Users').doc(user.uid), userPayload, { merge: true });

    // 2. Lowercase handle lookup document (never store PII like email in public lookup docs)
    if (!usernameSnap.exists) {
      batch.set(db.collection('usernames').doc(cleanHandle), {
        uid: user.uid,
        isManaged: false,
        createdAt: serverNow,
        updatedAt: serverNow
      });
    }

    // 3. Public profile document
    var profilePayload = {
      uid: user.uid,
      username: cleanHandle,
      displayName: resolvedDisplayName,
      displayNameLower: resolvedDisplayName.toLowerCase(),
      updatedAt: serverNow
    };
    if (!existingProfileSnap.exists) {
      profilePayload.bio = '';
      profilePayload.photoUrl = resolvedPhotoUrl;
      profilePayload.profileType = 'person';
      profilePayload.isBusiness = false;
      profilePayload.isOpenToPublic = false;
      profilePayload.isManaged = false;
      profilePayload.isCurator = false;
      profilePayload.isAdmin = false;
      profilePayload.addressVisibility = 'private';
      profilePayload.isAddressPublic = false;
      profilePayload.followerCount = 0;
      profilePayload.followingCount = 0;
      profilePayload.xHandle = '';
      profilePayload.xHandleHidden = false;
      profilePayload.instagramHandle = '';
      profilePayload.instagramHandleHidden = false;
      profilePayload.githubHandle = '';
      profilePayload.githubHandleHidden = false;
      profilePayload.wikipediaTitle = '';
      profilePayload.wikipediaUrl = '';
      profilePayload.wikipediaHidden = false;
      profilePayload.createdAt = serverNow;
    } else if (resolvedPhotoUrl && !(existingProfileSnap.data() && existingProfileSnap.data().photoUrl)) {
      profilePayload.photoUrl = resolvedPhotoUrl;
    }
    batch.set(db.collection('profiles').doc(user.uid), profilePayload, { merge: true });

    // 4. Uppercase shortcode registry document
    if (!upperShortSnap.exists) {
      batch.set(db.collection('shortcodes').doc(shortcodeKey), {
        type: 'user',
        contentId: user.uid,
        displayCode: cleanHandle,
        createdAt: serverNow
      });
    }

    return batch.commit().then(function() {
      return cleanHandle;
    });
  });
};

window.logoutFromFirebase = function() { return firebase.auth().signOut(); };
window.getCurrentUserId = function() { return firebase.auth().currentUser ? firebase.auth().currentUser.uid : null; };
window.getCurrentUserEmail = function() { return firebase.auth().currentUser ? firebase.auth().currentUser.email : null; };
window.isCurrentUserAnonymous = function() {
  var u = firebase.auth().currentUser;
  return !!(u && u.isAnonymous);
};
// Step 5 Guest-as-Clone: creates a RAM-only (persistence NONE) anonymous clone UID
// so closing/refreshing the browser abandons that clone permanently.
window.signInAsGuestClone = function() {
  var existing = firebase.auth().currentUser;
  if (existing && existing.uid) {
    return Promise.resolve(existing.uid);
  }
  return window.ensureAppCheckReady().then(function() {
    var nonePersistence = (firebase.auth.Auth && firebase.auth.Auth.Persistence && firebase.auth.Auth.Persistence.NONE) || 'none';
    return firebase.auth().setPersistence(nonePersistence);
  }).then(function() {
    return firebase.auth().signInAnonymously();
  }).then(function(cred) {
    return (cred && cred.user && cred.user.uid) ? cred.user.uid : '';
  });
};
window.isCurrentUserEmailVerified = function() {
  var u = firebase.auth().currentUser;
  return !!(u && u.emailVerified);
};
var _emailVerificationReloadPromise = null;
var _lastAutoVerificationCheckMs = 0;

window.reloadAndCheckEmailVerified = function() {
  var u = firebase.auth().currentUser;
  if (!u) return Promise.resolve(false);
  if (_emailVerificationReloadPromise) {
    return _emailVerificationReloadPromise;
  }
  var checkPromise = u.reload().then(function() {
    var updated = firebase.auth().currentUser;
    if (!updated || !updated.emailVerified) {
      return false;
    }
    if (typeof updated.getIdToken === 'function') {
      return updated.getIdToken(true).then(function() {
        return true;
      });
    }
    return true;
  }).then(
    function(res) {
      _emailVerificationReloadPromise = null;
      return res;
    },
    function(err) {
      _emailVerificationReloadPromise = null;
      throw err;
    }
  );
  _emailVerificationReloadPromise = checkPromise;
  return checkPromise;
};
window.sendEmailVerificationFirebase = function() {
  var u = firebase.auth().currentUser;
  if (!u) {
    return Promise.reject(new Error('You must be signed in to verify your email.'));
  }
  if (u.emailVerified) {
    if (typeof u.getIdToken === 'function') {
      return u.getIdToken(true).then(function() {
        return 'already_verified';
      });
    }
    return Promise.resolve('already_verified');
  }
  return window.reloadAndCheckEmailVerified().catch(function() {
    return !!(firebase.auth().currentUser && firebase.auth().currentUser.emailVerified);
  }).then(function(alreadyVerified) {
    if (alreadyVerified) {
      return 'already_verified';
    }
    var target = firebase.auth().currentUser || u;
    return target.sendEmailVerification().then(function() {
      return 'sent';
    });
  });
};

window.applyEmailActionCodeFirebase = function(oobCode) {
  var code = (oobCode || '').trim();
  if (!code) return Promise.reject(new Error('Missing verification code.'));
  return window.ensureAppCheckReady().then(function() {
    return firebase.auth().applyActionCode(code);
  }).then(function() {
    var u = firebase.auth().currentUser;
    if (!u) return 'verified';
    return window.reloadAndCheckEmailVerified().then(function(verified) {
      if (verified && typeof window.dispatchEvent === 'function' && typeof CustomEvent === 'function') {
        try {
          window.dispatchEvent(new CustomEvent('bqopd:email-verified'));
        } catch (_) {}
      }
      return 'verified';
    }).catch(function() {
      return 'verified';
    });
  });
};

window.verifyPasswordResetCodeFirebase = function(oobCode) {
  var code = (oobCode || '').trim();
  if (!code) return Promise.reject(new Error('Missing password reset code.'));
  return window.ensureAppCheckReady().then(function() {
    return firebase.auth().verifyPasswordResetCode(code);
  });
};

window.confirmPasswordResetFirebase = function(oobCode, newPassword) {
  var code = (oobCode || '').trim();
  if (!code) return Promise.reject(new Error('Missing password reset code.'));
  return window.ensureAppCheckReady().then(function() {
    return firebase.auth().confirmPasswordReset(code, newPassword || '');
  }).then(function() {
    return 'reset';
  });
};

window.checkAndApplyRecoverEmailFirebase = function(oobCode) {
  var code = (oobCode || '').trim();
  if (!code) return Promise.reject(new Error('Missing recovery code.'));
  return window.ensureAppCheckReady().then(function() {
    return firebase.auth().checkActionCode(code);
  }).then(function(info) {
    var restoredEmail = (info && info.data && info.data.email) ? String(info.data.email) : '';
    return firebase.auth().applyActionCode(code).then(function() {
      return restoredEmail;
    });
  });
};

(function initEmailVerificationAutoRefresh() {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;
  if (window.__bqopdEmailVerificationAutoRefreshInit) return;
  window.__bqopdEmailVerificationAutoRefreshInit = true;

  function maybeRefreshUnverifiedUser() {
    try {
      if (document.visibilityState === 'hidden') return;
      if (typeof firebase === 'undefined' || typeof firebase.auth !== 'function') return;
      var u = firebase.auth().currentUser;
      if (!u || u.isAnonymous || u.emailVerified) return;

      var now = Date.now();
      if (_emailVerificationReloadPromise || (now - _lastAutoVerificationCheckMs) < 5000) {
        return;
      }
      _lastAutoVerificationCheckMs = now;
      window.reloadAndCheckEmailVerified().then(function(verified) {
        if (verified) {
          try {
            window.dispatchEvent(new CustomEvent('bqopd:email-verified'));
          } catch (_) {}
        }
      }).catch(function() {});
    } catch (_) {}
  }

  document.addEventListener('visibilitychange', maybeRefreshUnverifiedUser);
  window.addEventListener('focus', maybeRefreshUnverifiedUser);
})();
window.getCurrentUserProviderIds = function() {
  var u = firebase.auth().currentUser;
  if (!u || !Array.isArray(u.providerData)) return '[]';
  var ids = u.providerData
    .map(function(p) { return p && p.providerId ? String(p.providerId) : ''; })
    .filter(function(id) { return !!id; });
  return JSON.stringify(ids);
};
window.reauthenticateWithPasswordFirebase = function(currentPassword) {
  var u = firebase.auth().currentUser;
  if (!u || !u.email) {
    return Promise.reject(new Error('You must be signed in with an email/password account.'));
  }
  var cred = firebase.auth.EmailAuthProvider.credential(u.email, currentPassword || '');
  return u.reauthenticateWithCredential(cred).then(function() {
    return 'ok';
  });
};
window.reauthenticateWithGoogleFirebase = function() {
  var u = firebase.auth().currentUser;
  if (!u) {
    return Promise.reject(new Error('You must be signed in to re-authenticate.'));
  }
  var provider = new firebase.auth.GoogleAuthProvider();
  provider.setCustomParameters({ prompt: 'select_account' });
  return u.reauthenticateWithPopup(provider).then(function() {
    return 'ok';
  });
};
window.changePasswordWithFirebase = function(currentPassword, newPassword) {
  var u = firebase.auth().currentUser;
  if (!u || !u.email) {
    return Promise.reject(new Error('Password changes are only available for email/password accounts.'));
  }
  var cred = firebase.auth.EmailAuthProvider.credential(u.email, currentPassword || '');
  return u.reauthenticateWithCredential(cred).then(function() {
    return u.updatePassword(newPassword || '');
  }).then(function() {
    return 'ok';
  });
};
window.deleteMyAccountWithFirebase = function() {
  var u = firebase.auth().currentUser;
  if (!u) {
    return Promise.reject(new Error('You must be signed in to delete your account.'));
  }
  return window.fnCall('delete_my_account', '{}').then(function(resStr) {
    return firebase.auth().signOut().catch(function() {}).then(function() {
      return resStr || '{"status":"success"}';
    });
  });
};
window.getAuthClaims = function(forceRefresh) {
  var user = firebase.auth().currentUser;
  if (!user) return Promise.resolve('{}');
  return user.getIdTokenResult(!!forceRefresh).then(function(res) {
    return JSON.stringify(res.claims || {});
  }).catch(function(err) {
    console.error("getAuthClaims error:", err);
    return '{}';
  });
};
window.onAuthStateChangedListener = function(callback) {
  firebase.auth().onAuthStateChanged(function(user) {
    callback(
      user ? user.uid : null,
      user ? user.email : null,
      !!(user && user.isAnonymous)
    );
  });
};

function serializeFirebaseData(data) {
  if (data === null || data === undefined) return data;
  if (data.toDate && typeof data.toDate === 'function') {
    return { __type: 'timestamp', iso: data.toDate().toISOString() };
  }
  if (Array.isArray(data)) return data.map(serializeFirebaseData);
  if (typeof data === 'object') {
    let res = {};
    for (let key in data) res[key] = serializeFirebaseData(data[key]);
    return res;
  }
  return data;
}

function parseFirebaseOps(obj) {
  if (obj === null || typeof obj !== 'object') return obj;
  if (Array.isArray(obj)) return obj.map(parseFirebaseOps);
  if (obj.__op === 'serverTimestamp') return firebase.firestore.FieldValue.serverTimestamp();
  if (obj.__op === 'increment') return firebase.firestore.FieldValue.increment(obj.value);
  if (obj.__op === 'arrayUnion') return firebase.firestore.FieldValue.arrayUnion.apply(null, obj.values);
  if (obj.__op === 'arrayRemove') return firebase.firestore.FieldValue.arrayRemove.apply(null, obj.values);
  if (obj.__op === 'delete') return firebase.firestore.FieldValue.delete();
  let res = {};
  for (let key in obj) res[key] = parseFirebaseOps(obj[key]);
  return res;
}

window.fsGetDoc = function(path) {
  return window.ensureAppCheckReady().then(function() {
    return db.doc(path).get();
  })
    .then(function(d) {
      return JSON.stringify({
        id: d.id,
        path: d.ref.path,
        exists: d.exists,
        data: d.exists ? serializeFirebaseData(d.data()) : null
      });
    })
    .catch(function(err) {
      return JSON.stringify({id: '', path: path, exists: false, error: err.message});
    });
};

window.fsListenDoc = function(path, dartCallback, onErrorCallback) {
  var disposed = false;
  var realUnsub = null;
  function attach() {
    if (disposed) return;
    realUnsub = db.doc(path).onSnapshot(
      function(d) {
        if (disposed) return;
        dartCallback(JSON.stringify({
          id: d.id,
          path: d.ref.path,
          exists: d.exists,
          data: d.exists ? serializeFirebaseData(d.data()) : null
        }));
      },
      function(err) {
        if (disposed) return;
        if (typeof onErrorCallback === 'function') {
          onErrorCallback(err && err.message ? err.message : String(err));
        } else {
          console.error("fsListenDoc error on path " + path + ":", err);
        }
      }
    );
  }
  if (typeof window.ensureAppCheckReady === 'function') {
    window.ensureAppCheckReady().then(attach);
  } else {
    attach();
  }
  var unsub = function() {
    disposed = true;
    if (typeof realUnsub === 'function') realUnsub();
  };
  unsub.callAsFunction = unsub;
  return unsub;
};

window.fsListenQuery = function(path, field, op, valueJson, orderBy, desc, dartCallback, onErrorCallback) {
  let q = db.collection(path);
  if (field && op && valueJson) {
    q = q.where(field, op, JSON.parse(valueJson));
  }
  if (orderBy) {
    let dir = desc ? 'desc' : 'asc';
    q = q.orderBy(orderBy, dir);
  }
  var unsub = q.onSnapshot(
    function(s) {
      let docs = s.docs.map(function(d) {
        return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
      });
      dartCallback(JSON.stringify(docs));
    },
    function(err) {
      if (typeof onErrorCallback === 'function') {
        onErrorCallback(err && err.message ? err.message : String(err));
      } else {
        console.error("fsListenQuery error on path " + path + ":", err);
      }
    }
  );
  unsub.callAsFunction = unsub;
  return unsub;
};

function _applyMultiQueryFilters(colRef, filtersJson, orderBy, desc, limitCount) {
  let q = colRef;
  if (filtersJson) {
    let filters = [];
    try {
      filters = JSON.parse(filtersJson);
    } catch (_) {}
    if (Array.isArray(filters)) {
      for (let i = 0; i < filters.length; i++) {
        const f = filters[i];
        if (f && f.field && f.op && f.value !== undefined) {
          q = q.where(f.field, f.op, f.value);
        }
      }
    }
  }
  if (orderBy) {
    q = q.orderBy(orderBy, desc ? 'desc' : 'asc');
  }
  if (limitCount && limitCount > 0) {
    q = q.limit(limitCount);
  }
  return q;
}

window.fsListenQueryMulti = function(path, filtersJson, orderBy, desc, dartCallback, onErrorCallback) {
  let q = _applyMultiQueryFilters(db.collection(path), filtersJson, orderBy, desc, 0);
  var unsub = q.onSnapshot(
    function(s) {
      let docs = s.docs.map(function(d) {
        return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
      });
      dartCallback(JSON.stringify(docs));
    },
    function(err) {
      if (typeof onErrorCallback === 'function') {
        onErrorCallback(err && err.message ? err.message : String(err));
      } else {
        console.error("fsListenQueryMulti error on path " + path + ":", err);
      }
    }
  );
  unsub.callAsFunction = unsub;
  return unsub;
};

// Bounded real-time listener (e.g. latest N room chat events) gated behind App Check readiness.
window.fsListenQueryLimit = function(path, orderBy, desc, limitCount, dartCallback, onErrorCallback) {
  var cancelled = false;
  var innerUnsub = null;
  window.ensureAppCheckReady().then(function() {
    if (cancelled) return;
    let q = _applyMultiQueryFilters(db.collection(path), '', orderBy, desc, limitCount);
    innerUnsub = q.onSnapshot(
      function(s) {
        let docs = s.docs.map(function(d) {
          return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
        });
        dartCallback(JSON.stringify(docs));
      },
      function(err) {
        if (typeof onErrorCallback === 'function') {
          onErrorCallback(err && err.message ? err.message : String(err));
        } else {
          console.error("fsListenQueryLimit error on path " + path + ":", err);
        }
      }
    );
  });
  var unsub = function() {
    cancelled = true;
    if (typeof innerUnsub === 'function') innerUnsub();
  };
  unsub.callAsFunction = unsub;
  return unsub;
};

window.fsListenPublishedFanzineImages = function(fanzineId, dartCallback, onErrorCallback) {
  let q = db.collection('images')
    .where('usedInFanzines', 'array-contains', fanzineId)
    .where('status', '==', 'published');
  var unsub = q.onSnapshot(
    function(s) {
      let docs = s.docs.map(function(d) {
        return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
      });
      dartCallback(JSON.stringify(docs));
    },
    function(err) {
      if (typeof onErrorCallback === 'function') {
        onErrorCallback(err && err.message ? err.message : String(err));
      } else {
        console.warn("fsListenPublishedFanzineImages fallback:", err);
      }
    }
  );
  unsub.callAsFunction = unsub;
  return unsub;
};

window.fsListenCommentsForImage = function(imageId, currentUid, dartCallback) {
  if (!imageId) {
    dartCallback('[]');
    var noop = function() {};
    noop.callAsFunction = noop;
    return noop;
  }

  var col = db.collection('artifacts').doc('bqopd').collection('public').doc('data').collection('comments');
  var buckets = {};
  var unsubs = [];
  var disposed = false;

  function emitMerged() {
    if (disposed) return;
    var merged = {};
    Object.keys(buckets).forEach(function(bucketKey) {
      (buckets[bucketKey] || []).forEach(function(docObj) {
        if (docObj && docObj.id) {
          merged[docObj.id] = docObj;
        }
      });
    });
    dartCallback(JSON.stringify(Object.keys(merged).map(function(k) { return merged[k]; })));
  }

  function attach(bucketKey, query) {
    try {
      var u = query.onSnapshot(
        function(s) {
          buckets[bucketKey] = s.docs.map(function(d) {
            return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
          });
          emitMerged();
        },
        function(err) {
          console.warn('fsListenCommentsForImage (' + bucketKey + ') warning:', err && err.message ? err.message : err);
        }
      );
      unsubs.push(u);
    } catch (e) {
      console.warn('fsListenCommentsForImage attach error (' + bucketKey + '):', e);
    }
  }

  // 1. Public printed comments (printed on this page, about this page, or legacy contentId)
  attach('printed', col.where('printedImageIds', 'array-contains', imageId).where('printStatus', '==', 'printed'));
  attach('aboutPrinted', col.where('aboutImageId', '==', imageId).where('printStatus', '==', 'printed'));
  attach('contentPrinted', col.where('contentId', '==', imageId).where('printStatus', '==', 'printed'));

  // 2. Signed-in user's own queued comments/replies on this page
  if (currentUid) {
    attach('aboutOwn', col.where('aboutImageId', '==', imageId).where('authorUid', '==', currentUid));
    attach('contentOwn', col.where('contentId', '==', imageId).where('authorUid', '==', currentUid));
  }

  // 3. Staff (Admin / Moderator / Curator) see all queued + legacy comments on this page
  try {
    var user = firebase.auth().currentUser;
    if (user && typeof user.getIdTokenResult === 'function') {
      user.getIdTokenResult().then(function(tokenRes) {
        if (disposed || !tokenRes || !tokenRes.claims) return;
        var c = tokenRes.claims;
        if (c.admin === true || c.moderator === true || c.curator === true) {
          attach('aboutStaff', col.where('aboutImageId', '==', imageId));
          attach('contentStaff', col.where('contentId', '==', imageId));
        }
      }).catch(function() {});
    }
  } catch (_) {}

  var masterUnsub = function() {
    disposed = true;
    unsubs.forEach(function(u) {
      try { if (typeof u === 'function') u(); } catch (_) {}
    });
    unsubs = [];
  };
  masterUnsub.callAsFunction = masterUnsub;
  return masterUnsub;
};

window.fsUpdateDoc = function(path, dataStr) {
  return db.doc(path).update(parseFirebaseOps(JSON.parse(dataStr))).catch(function(err) {
    console.error("fsUpdateDoc error:", err);
    throw err;
  });
};

window.fsSetDoc = function(path, dataStr, merge) {
  return db.doc(path).set(parseFirebaseOps(JSON.parse(dataStr)), {merge: merge}).catch(function(err) {
    console.error("fsSetDoc error:", err);
    throw err;
  });
};

window.fsDeleteDoc = function(path) {
  return db.doc(path).delete().catch(function(err) {
    console.error("fsDeleteDoc error:", err);
    throw err;
  });
};

window.fsAddDoc = function(path, dataStr) {
  return db.collection(path).add(parseFirebaseOps(JSON.parse(dataStr))).then(function(r) {
    return r.id;
  }).catch(function(err) {
    console.error("fsAddDoc error:", err);
    throw err;
  });
};

window.fsBatchCommit = function(opsStr) {
  var ops = JSON.parse(opsStr || '[]');
  if (!Array.isArray(ops) || ops.length === 0) {
    return Promise.resolve();
  }
  var batch = db.batch();
  for (var i = 0; i < ops.length; i++) {
    var item = ops[i];
    if (!item || !item.path || !item.op) continue;
    var ref = db.doc(item.path);
    if (item.op === 'set') {
      batch.set(ref, parseFirebaseOps(item.data || {}), {merge: !!item.merge});
    } else if (item.op === 'update') {
      batch.update(ref, parseFirebaseOps(item.data || {}));
    } else if (item.op === 'delete') {
      batch.delete(ref);
    }
  }
  return batch.commit().catch(function(err) {
    console.error("fsBatchCommit error:", err);
    throw err;
  });
};

window.fsQuery = function(path, field, op, valueJson, orderBy) {
  return window.ensureAppCheckReady().then(function() {
    let q = db.collection(path);
    if (field && op && valueJson) {
      q = q.where(field, op, JSON.parse(valueJson));
    }
    if (orderBy) q = q.orderBy(orderBy);
    return q.get();
  })
    .then(function(s) {
      return JSON.stringify(s.docs.map(function(d) {
        return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
      }));
    })
    .catch(function(err) {
      console.error("fsQuery error:", err);
      return JSON.stringify([]);
    });
};

window.fsQueryMulti = function(path, filtersJson, orderBy, desc, limitCount) {
  return window.ensureAppCheckReady().then(function() {
    let q = _applyMultiQueryFilters(db.collection(path), filtersJson, orderBy, desc, limitCount);
    return q.get();
  })
    .then(function(s) {
      return JSON.stringify(s.docs.map(function(d) {
        return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
      }));
    })
    .catch(function(err) {
      console.error("fsQueryMulti error on " + path + ":", err);
      return JSON.stringify([]);
    });
};

// Bounded query with optional limit (avoids full-collection downloads when only N docs are needed)
window.fsQueryLimit = function(path, field, op, valueJson, orderBy, desc, limitCount) {
  return window.ensureAppCheckReady().then(function() {
    let q = db.collection(path);
    if (field && op && valueJson) {
      q = q.where(field, op, JSON.parse(valueJson));
    }
    if (orderBy) {
      q = q.orderBy(orderBy, desc ? 'desc' : 'asc');
    }
    if (limitCount && limitCount > 0) {
      q = q.limit(limitCount);
    }
    return q.get();
  })
    .then(function(s) {
      return JSON.stringify(s.docs.map(function(d) {
        return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
      }));
    })
    .catch(function(err) {
      console.error("fsQueryLimit error on " + path + ":", err);
      return JSON.stringify([]);
    });
};

// Prefix range query (`field >= prefix` and `field <= prefix + '\uf8ff'`) with bounded limit
window.fsQueryPrefix = function(path, field, prefix, limitCount) {
  var cleanPrefix = (prefix || '').toString();
  if (!cleanPrefix) {
    return Promise.resolve(JSON.stringify([]));
  }
  var q = db.collection(path)
    .where(field, '>=', cleanPrefix)
    .where(field, '<=', cleanPrefix + '\uf8ff')
    .orderBy(field, 'asc')
    .limit(limitCount && limitCount > 0 ? limitCount : 20);

  return q.get()
    .then(function(s) {
      return JSON.stringify(s.docs.map(function(d) {
        return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
      }));
    })
    .catch(function(err) {
      console.error("fsQueryPrefix error on " + path + "." + field + ":", err);
      return JSON.stringify([]);
    });
};

// Cursor-paginated query (`orderBy` + optional `startAfterValue` + `limit`) for admin tables
window.fsQueryPaged = function(path, field, op, valueJson, orderBy, desc, startAfterJson, limitCount) {
  var q = db.collection(path);
  if (field && op && valueJson) {
    q = q.where(field, op, JSON.parse(valueJson));
  }
  if (orderBy) {
    q = q.orderBy(orderBy, desc ? 'desc' : 'asc');
  }
  if (startAfterJson) {
    var cursorVal = JSON.parse(startAfterJson);
    if (cursorVal !== null && cursorVal !== undefined && cursorVal !== '') {
      q = q.startAfter(cursorVal);
    }
  }
  var pageSize = (limitCount && limitCount > 0) ? limitCount : 20;
  q = q.limit(pageSize);

  return q.get()
    .then(function(s) {
      return JSON.stringify(s.docs.map(function(d) {
        return {id: d.id, path: d.ref.path, exists: d.exists, data: serializeFirebaseData(d.data())};
      }));
    })
    .catch(function(err) {
      console.error("fsQueryPaged error on " + path + ":", err);
      return JSON.stringify([]);
    });
};

window.fnCall = function(name, dataStr) {
  return window.ensureFirebaseFunctions().then(function(fns) {
    return fns.httpsCallable(name, { timeout: 300000 })(JSON.parse(dataStr));
  }).then(function(r) {
    return JSON.stringify(r.data);
  }).catch(function(err) {
    console.error("fnCall error on " + name + ":", err);
    throw err;
  });
};

window.stUpload = function(path, bytes, contentType) {
  return window.ensureFirebaseStorage().then(function(st) {
    return st.ref(path).put(bytes, {contentType: contentType});
  }).then(function(s) {
    return s.ref.getDownloadURL();
  }).catch(function(err) {
    console.error("stUpload error:", err);
    throw err;
  });
};

let _scratchMeasureCtx = null;
function getScratchMeasureCtx() {
  if (!_scratchMeasureCtx) {
    const c = document.createElement('canvas');
    c.width = 1;
    c.height = 1;
    _scratchMeasureCtx = c.getContext('2d');
  }
  return _scratchMeasureCtx;
}

function _extractImgDimensionsJS(rawParams) {
  let width = null, height = null, ratio = null;
  const dimMatch = /(\d+)\s*[xX]\s*(\d+)/.exec(rawParams);
  if (dimMatch) {
    width = parseFloat(dimMatch[1]);
    height = parseFloat(dimMatch[2]);
  }
  const wMatch = /width=(\d+(?:\.\d+)?)/i.exec(rawParams);
  if (wMatch) width = parseFloat(wMatch[1]);
  const hMatch = /height=(\d+(?:\.\d+)?)/i.exec(rawParams);
  if (hMatch) height = parseFloat(hMatch[1]);
  const rMatch = /(?:ratio|aspectRatio)=(\d+(?:\.\d+)?)/i.exec(rawParams);
  if (rMatch) ratio = parseFloat(rMatch[1]);
  if (ratio === null && width && height && height > 0) {
    ratio = width / height;
  }
  return { width, height, aspectRatio: ratio };
}

function _toVisualDisplayTextJS(raw) {
  if (!raw) return raw;
  let cleaned = raw.replace(/\[\[(.*?)\]\]/g, (_, inner) => {
    const pipeIdx = inner.indexOf('|');
    return (pipeIdx >= 0 ? inner.substring(0, pipeIdx) : inner).trim();
  });
  cleaned = cleaned.replace(/\*\*(.+?)\*\*/g, '$1');
  return cleaned;
}

window.measurePublisherPages = (text) => {
  if (!text || typeof text !== 'string' || !text.trim()) {
    return 0;
  }

  const GRID_TOP = 33;
  const ROW_HEIGHT = 49;
  const colWidth = 608;
  const maxY = 3120;
  const ctx = getScratchMeasureCtx();
  const hrRegex = /^(?:-{3,}|\*{3,}|_{3,})$/;

  function gridStepForFontSize(fontSize) {
    const rows = Math.max(1, Math.ceil(fontSize / ROW_HEIGHT));
    return rows * ROW_HEIGHT;
  }

  function calcImageHeight(dims) {
    if (dims && dims.aspectRatio && dims.aspectRatio > 0) return colWidth / dims.aspectRatio;
    if (dims && dims.width && dims.height && dims.width > 0 && dims.height > 0) return colWidth * (dims.height / dims.width);
    return colWidth / 0.625;
  }

  let pageCount = 0;
  let colIndex = 0;
  let currentY = GRID_TOP;

  function advanceToNextColumn() {
    colIndex++;
    currentY = GRID_TOP;
    if (colIndex >= 3) {
      pageCount++;
      colIndex = 0;
    }
  }

  function wrapText(textToWrap, fontSize, fontName, bold, italic = false) {
    ctx.font = `${italic ? 'italic ' : ''}${bold ? 'bold ' : ''}${fontSize}px "${fontName}", Arimo, sans-serif`;
    const words = textToWrap.split(' ');
    const lines = [];
    let currentLine = "";
    for (let word of words) {
      const testLine = currentLine ? currentLine + " " + word : word;
      if (ctx.measureText(testLine).width > colWidth) {
        if (currentLine) lines.push(currentLine);
        currentLine = word;
      } else {
        currentLine = testLine;
      }
    }
    if (currentLine) lines.push(currentLine);
    return lines;
  }

  const lines = text.split('\n');
  const blocks = [];
  let currentParagraph = "";

  function commitParagraph() {
    const pText = currentParagraph.trim();
    if (!pText) return;

    const imageRegex = /^(?:\{\{|\[\[)IMAGE(?::\s*(.*?))?(?:\}\}|\]\])$/i;
    const templateRegex = /^(?:\{\{|\[\[)TEMPLATE_(\d+):\s*([^|]+)\s*\|\s*(.*?)(?:\}\}|\]\])$/i;
    const colBreakRegex = /^(?:\{\{|\[\[)COLUMN_BREAK(?:\}\}|\]\])$/i;
    const pageBreakRegex = /^(?:\{\{|\[\[)PAGE_BREAK(?:\}\}|\]\])$/i;
    const noGapRegex = /^(?:\{\{|\[\[)NO_GAP(?:\}\}|\]\])$/i;

    const match = imageRegex.exec(pText);
    const tMatch = templateRegex.exec(pText);
    const cbMatch = colBreakRegex.exec(pText);
    const pbMatch = pageBreakRegex.exec(pText);
    const ngMatch = noGapRegex.exec(pText);

    if (match) {
      const rawArg = match[1] ? match[1].trim() : '';
      const parts = rawArg.split('|');
      const url = parts[0].trim();
      const rawParams = parts.length > 1 ? parts.slice(1).join('|') : '';
      blocks.push({ type: 'image', url: url, dims: _extractImgDimensionsJS(rawParams) });
    } else if (tMatch) {
      let targetRow = null;
      const rest = tMatch[3].trim();
      let captionText = rest;
      const rowMatch = /^row=(\d+)\s*\|\s*(.*)$/i.exec(captionText);
      if (rowMatch) {
        targetRow = parseInt(rowMatch[1]);
        captionText = rowMatch[2].trim();
      }
      blocks.push({ type: 'column_break' });
      blocks.push({
        type: 'template_block',
        templateNum: parseInt(tMatch[1]),
        url: tMatch[2].trim(),
        content: captionText,
        targetRow: targetRow,
        dims: _extractImgDimensionsJS(rest)
      });
      blocks.push({ type: 'column_break' });
    } else if (cbMatch || pText.toLowerCase() === 'column-break' || pText.toLowerCase() === 'column_break') {
      blocks.push({ type: 'column_break' });
    } else if (pbMatch || pText.toLowerCase() === 'page-break' || pText.toLowerCase() === 'page_break') {
      blocks.push({ type: 'page_break' });
    } else if (ngMatch) {
      blocks.push({ type: 'no_gap' });
    } else if (hrRegex.test(pText)) {
      blocks.push({ type: 'horizontal_rule' });
    } else if (pText.startsWith('#### ')) {
      blocks.push({ type: 'h4', content: pText.substring(5).trim(), raw: pText });
    } else if (pText.startsWith('### ')) {
      blocks.push({ type: 'h3', content: pText.substring(4).trim(), raw: pText });
    } else if (pText.startsWith('## ')) {
      blocks.push({ type: 'h2', content: pText.substring(3).trim(), raw: pText });
    } else if (pText.startsWith('# ')) {
      blocks.push({ type: 'h1', content: pText.substring(2).trim(), raw: pText });
    } else if (pText.startsWith('* ') || pText.startsWith('- ')) {
      blocks.push({ type: 'bullet', content: pText.substring(2).trim(), raw: pText });
    } else {
      blocks.push({ type: 'text', content: pText, raw: pText });
    }
    currentParagraph = "";
  }

  for (let line of lines) {
    const cleanLine = line.trim();
    if (cleanLine === "") {
      commitParagraph();
    } else if (
      cleanLine.startsWith('# ') ||
      cleanLine.startsWith('## ') ||
      cleanLine.startsWith('### ') ||
      cleanLine.startsWith('#### ') ||
      cleanLine.startsWith('* ') ||
      cleanLine.startsWith('- ') ||
      cleanLine.startsWith('{{') ||
      cleanLine.startsWith('[[') ||
      hrRegex.test(cleanLine)
    ) {
      commitParagraph();
      currentParagraph = cleanLine;
      commitParagraph();
    } else {
      currentParagraph = currentParagraph ? currentParagraph + " " + cleanLine : cleanLine;
    }
  }
  commitParagraph();

  for (let bIdx = 0; bIdx < blocks.length; bIdx++) {
    const block = blocks[bIdx];
    if (block.type === 'no_gap') {
      continue;
    }
    if (block.type === 'column_break') {
      if (currentY > GRID_TOP) {
        advanceToNextColumn();
      }
      continue;
    }
    if (block.type === 'page_break') {
      const isExplicitRepeat = bIdx > 0 && blocks[bIdx - 1].type === 'page_break';
      if (currentY > GRID_TOP || colIndex > 0 || isExplicitRepeat) {
        pageCount++;
        colIndex = 0;
        currentY = GRID_TOP;
      }
      continue;
    }
    if (block.type === 'horizontal_rule') {
      if (currentY + ROW_HEIGHT > maxY) {
        advanceToNextColumn();
      }
      currentY += ROW_HEIGHT;
      continue;
    }

    if (block.type === 'image') {
      const drawHeight = calcImageHeight(block.dims);
      const rowsNeeded = Math.max(1, Math.ceil(drawHeight / ROW_HEIGHT));
      const totalImageBlockHeight = rowsNeeded * ROW_HEIGHT;

      if (currentY + totalImageBlockHeight > maxY) {
        advanceToNextColumn();
      }
      currentY += totalImageBlockHeight;
    } else if (block.type === 'template_block' && block.templateNum === 1) {
      const imgHeight = calcImageHeight(block.dims);
      const fontSize = 40;
      const fontName = 'Arimo';
      const captionStep = gridStepForFontSize(fontSize);
      const linesToDraw = wrapText(_toVisualDisplayTextJS(block.content), fontSize, fontName, false, false);
      const totalTextHeight = linesToDraw.length * captionStep;

      if (block.targetRow !== null && block.targetRow !== undefined) {
        let targetYBottom = GRID_TOP + block.targetRow * ROW_HEIGHT;
        let targetYTop = targetYBottom - imgHeight;
        if (currentY > targetYTop || targetYBottom + totalTextHeight > maxY) {
          advanceToNextColumn();
          targetYBottom = GRID_TOP + block.targetRow * ROW_HEIGHT;
          targetYTop = targetYBottom - imgHeight;
        }
        let captionY = targetYBottom;
        for (let line of linesToDraw) {
          if (captionY + captionStep > maxY) {
            advanceToNextColumn();
            captionY = currentY;
          }
          captionY += captionStep;
        }
        currentY = linesToDraw.length > 0 ? captionY + ROW_HEIGHT : captionY;
      } else {
        const imgRowsNeeded = Math.max(1, Math.ceil(imgHeight / ROW_HEIGHT));
        const imgBlockHeight = imgRowsNeeded * ROW_HEIGHT;
        const totalBlockHeight = imgBlockHeight + totalTextHeight;
        if (currentY + totalBlockHeight > maxY) {
          advanceToNextColumn();
        }
        let captionY = currentY + imgBlockHeight;
        for (let line of linesToDraw) {
          if (captionY + captionStep > maxY) {
            advanceToNextColumn();
            captionY = currentY;
          }
          captionY += captionStep;
        }
        currentY = linesToDraw.length > 0 ? captionY + ROW_HEIGHT : captionY;
      }
    } else {
      let fontSize, fontName, bold = false, italic = false;
      if (block.type === 'h1') {
        fontSize = 60; fontName = 'Anton'; bold = false;
      } else if (block.type === 'h2') {
        fontSize = 46; fontName = 'Anton'; bold = false;
      } else if (block.type === 'h3') {
        fontSize = 40; fontName = 'Anton'; bold = false;
      } else if (block.type === 'h4') {
        fontSize = 30; fontName = 'Arimo'; bold = false; italic = true;
      } else {
        fontSize = 40; fontName = 'Arimo'; bold = false;
      }
      const step = gridStepForFontSize(fontSize);

      const isBullet = block.type === 'bullet';
      const visualContent = _toVisualDisplayTextJS(block.content);
      const textToWrap = isBullet ? "    " + visualContent : visualContent;
      const linesToDraw = wrapText(textToWrap, fontSize, fontName, bold, italic);

      for (let i = 0; i < linesToDraw.length; i++) {
        if (currentY + step > maxY) {
          advanceToNextColumn();
        }
        currentY += step;
      }
      const suppressTrailingRow = (bIdx + 1 < blocks.length && blocks[bIdx + 1].type === 'no_gap');
      if (!suppressTrailingRow) {
        currentY += ROW_HEIGHT;
      }
    }
  }

  if (currentY > GRID_TOP || colIndex > 0) {
    pageCount++;
  }

  return pageCount;
};
globalThis.measurePublisherPages = window.measurePublisherPages;

window.renderPublisherPages = async (text) => {
  const pagesResults = [];
  const GRID_TOP = 33;
  const ROW_HEIGHT = 49;
  const columnsX = [33, 696, 1359];
  const colWidth = 608;
  const maxY = 3120;
  const hrRegex = /^(?:-{3,}|\*{3,}|_{3,})$/;

  function gridStepForFontSize(fontSize) {
    const rows = Math.max(1, Math.ceil(fontSize / ROW_HEIGHT));
    return rows * ROW_HEIGHT;
  }

  function initPageCanvas() {
    const c = document.createElement('canvas');
    c.width = 2000;
    c.height = 3200;
    const context = c.getContext('2d');
    context.fillStyle = '#ffffff';
    context.fillRect(0, 0, 2000, 3200);
    context.lineWidth = 11;
    context.strokeStyle = '#000000';
    context.strokeRect(5.5, 5.5, 2000 - 11, 3200 - 11);
    context.fillStyle = '#000000';
    context.fillRect(663, 99, 11, 3200 - 198);
    context.fillRect(1326, 99, 11, 3200 - 198);
    return { canvas: c, ctx: context };
  }

  let active = initPageCanvas();
  let canvas = active.canvas;
  let ctx = active.ctx;
  let colIndex = 0;
  let currentY = GRID_TOP;
  let currentPageTextParts = [];

  function wrapText(textToWrap, fontSize, fontName, bold, italic = false) {
    ctx.font = `${italic ? 'italic ' : ''}${bold ? 'bold ' : ''}${fontSize}px "${fontName}", Arimo, sans-serif`;
    const words = textToWrap.split(' ');
    const lines = [];
    let currentLine = "";
    for (let word of words) {
      const testLine = currentLine ? currentLine + " " + word : word;
      if (ctx.measureText(testLine).width > colWidth) {
        if (currentLine) lines.push(currentLine);
        currentLine = word;
      } else {
        currentLine = testLine;
      }
    }
    if (currentLine) lines.push(currentLine);
    return lines;
  }

  function loadImage(url) {
    return new Promise((resolve) => {
      if (!url || typeof url !== 'string' || !url.trim()) {
        resolve(null);
        return;
      }
      const img = new Image();
      let timer = null;
      let settled = false;
      function finish(result) {
        if (settled) return;
        settled = true;
        if (timer) clearTimeout(timer);
        resolve(result);
      }
      timer = setTimeout(() => {
        console.warn('[loadImage Timeout] Bypassing stalled image:', url);
        finish(null);
      }, 3500);
      if (url.startsWith('http://') || url.startsWith('https://')) {
        img.crossOrigin = "anonymous";
      }
      img.onload = () => finish(img);
      img.onerror = (err) => {
        console.warn('[loadImage Error] Could not load:', url, err);
        finish(null);
      };
      img.src = url;
    });
  }

  function finalizeCurrentPage() {
    function getScaledBase64(targetWidth, targetHeight) {
      const scaledCanvas = document.createElement('canvas');
      scaledCanvas.width = targetWidth;
      scaledCanvas.height = targetHeight;
      const sCtx = scaledCanvas.getContext('2d');
      sCtx.drawImage(canvas, 0, 0, 2000, 3200, 0, 0, targetWidth, targetHeight);
      return scaledCanvas.toDataURL('image/webp', 0.8).split(',')[1];
    }

    const originalBase64 = canvas.toDataURL('image/webp', 0.9).split(',')[1];
    const listBase64 = getScaledBase64(800, 1280);
    const gridBase64 = getScaledBase64(450, 720);
    const pageText = currentPageTextParts.join('\n\n').trim();

    pagesResults.push({
      original: originalBase64,
      list: listBase64,
      grid: gridBase64,
      text: pageText
    });

    active = initPageCanvas();
    canvas = active.canvas;
    ctx = active.ctx;
    colIndex = 0;
    currentY = GRID_TOP;
    currentPageTextParts = [];
  }

  function advanceToNextColumn() {
    colIndex++;
    currentY = GRID_TOP;
    if (colIndex >= 3) {
      finalizeCurrentPage();
    }
  }

  const lines = text.split('\n');
  const blocks = [];
  let currentParagraph = "";

  function commitParagraph() {
    const pText = currentParagraph.trim();
    if (!pText) return;

    const imageRegex = /^(?:\{\{|\[\[)IMAGE(?::\s*(.*?))?(?:\}\}|\]\])$/i;
    const templateRegex = /^(?:\{\{|\[\[)TEMPLATE_(\d+):\s*([^|]+)\s*\|\s*(.*?)(?:\}\}|\]\])$/i;
    const colBreakRegex = /^(?:\{\{|\[\[)COLUMN_BREAK(?:\}\}|\]\])$/i;
    const pageBreakRegex = /^(?:\{\{|\[\[)PAGE_BREAK(?:\}\}|\]\])$/i;
    const noGapRegex = /^(?:\{\{|\[\[)NO_GAP(?:\}\}|\]\])$/i;

    const match = imageRegex.exec(pText);
    const tMatch = templateRegex.exec(pText);
    const cbMatch = colBreakRegex.exec(pText);
    const pbMatch = pageBreakRegex.exec(pText);
    const ngMatch = noGapRegex.exec(pText);

    if (match) {
      const rawArg = match[1] ? match[1].trim() : '';
      const parts = rawArg.split('|');
      const url = parts[0].trim();
      const rawParams = parts.length > 1 ? parts.slice(1).join('|') : '';
      blocks.push({ type: 'image', url: url, dims: _extractImgDimensionsJS(rawParams) });
    } else if (tMatch) {
      let targetRow = null;
      const rest = tMatch[3].trim();
      let captionText = rest;
      const rowMatch = /^row=(\d+)\s*\|\s*(.*)$/i.exec(captionText);
      if (rowMatch) {
        targetRow = parseInt(rowMatch[1]);
        captionText = rowMatch[2].trim();
      }
      blocks.push({ type: 'column_break' });
      blocks.push({
        type: 'template_block',
        templateNum: parseInt(tMatch[1]),
        url: tMatch[2].trim(),
        content: captionText,
        targetRow: targetRow,
        dims: _extractImgDimensionsJS(rest)
      });
      blocks.push({ type: 'column_break' });
    } else if (cbMatch || pText.toLowerCase() === 'column-break' || pText.toLowerCase() === 'column_break') {
      blocks.push({ type: 'column_break' });
    } else if (pbMatch || pText.toLowerCase() === 'page-break' || pText.toLowerCase() === 'page_break') {
      blocks.push({ type: 'page_break' });
    } else if (ngMatch) {
      blocks.push({ type: 'no_gap' });
    } else if (hrRegex.test(pText)) {
      blocks.push({ type: 'horizontal_rule' });
    } else if (pText.startsWith('#### ')) {
      blocks.push({ type: 'h4', content: pText.substring(5).trim(), raw: pText });
    } else if (pText.startsWith('### ')) {
      blocks.push({ type: 'h3', content: pText.substring(4).trim(), raw: pText });
    } else if (pText.startsWith('## ')) {
      blocks.push({ type: 'h2', content: pText.substring(3).trim(), raw: pText });
    } else if (pText.startsWith('# ')) {
      blocks.push({ type: 'h1', content: pText.substring(2).trim(), raw: pText });
    } else if (pText.startsWith('* ') || pText.startsWith('- ')) {
      blocks.push({ type: 'bullet', content: pText.substring(2).trim(), raw: pText });
    } else {
      blocks.push({ type: 'text', content: pText, raw: pText });
    }
    currentParagraph = "";
  }

  for (let line of lines) {
    const cleanLine = line.trim();
    if (cleanLine === "") {
      commitParagraph();
    } else if (
      cleanLine.startsWith('# ') ||
      cleanLine.startsWith('## ') ||
      cleanLine.startsWith('### ') ||
      cleanLine.startsWith('#### ') ||
      cleanLine.startsWith('* ') ||
      cleanLine.startsWith('- ') ||
      cleanLine.startsWith('{{') ||
      cleanLine.startsWith('[[') ||
      hrRegex.test(cleanLine)
    ) {
      commitParagraph();
      currentParagraph = cleanLine;
      commitParagraph();
    } else {
      currentParagraph = currentParagraph ? currentParagraph + " " + cleanLine : cleanLine;
    }
  }
  commitParagraph();

  for (let bIdx = 0; bIdx < blocks.length; bIdx++) {
    const block = blocks[bIdx];
    if (block.type === 'no_gap') {
      continue;
    }
    if (block.type === 'column_break') {
      if (currentY > GRID_TOP) {
        advanceToNextColumn();
      }
      continue;
    }
    if (block.type === 'page_break') {
      const isExplicitRepeat = bIdx > 0 && blocks[bIdx - 1].type === 'page_break';
      if (currentY > GRID_TOP || colIndex > 0 || currentPageTextParts.length > 0 || isExplicitRepeat) {
        finalizeCurrentPage();
      }
      continue;
    }
    if (block.type === 'horizontal_rule') {
      if (currentY + ROW_HEIGHT > maxY) {
        advanceToNextColumn();
      }
      const x = columnsX[colIndex];
      const ruleY = currentY + (ROW_HEIGHT / 2);
      ctx.save();
      ctx.beginPath();
      ctx.moveTo(x, ruleY);
      ctx.lineTo(x + colWidth, ruleY);
      ctx.lineWidth = 3;
      ctx.strokeStyle = '#000000';
      ctx.stroke();
      ctx.restore();
      currentY += ROW_HEIGHT;
      currentPageTextParts.push('---');
      continue;
    }

    if (block.type === 'image') {
      const targetUrl = block.url;
      let img = null;
      if (targetUrl && targetUrl.trim().length > 0) {
        img = await loadImage(targetUrl);
      }
      let drawHeight = colWidth / 0.625;
      if (img && img.width > 0 && img.height > 0) {
        drawHeight = colWidth * (img.height / img.width);
      } else if (block.dims && block.dims.aspectRatio && block.dims.aspectRatio > 0) {
        drawHeight = colWidth / block.dims.aspectRatio;
      } else if (block.dims && block.dims.width && block.dims.height && block.dims.width > 0 && block.dims.height > 0) {
        drawHeight = colWidth * (block.dims.height / block.dims.width);
      }
      const rowsNeeded = Math.max(1, Math.ceil(drawHeight / ROW_HEIGHT));
      const totalImageBlockHeight = rowsNeeded * ROW_HEIGHT;

      if (currentY + totalImageBlockHeight > maxY) {
        advanceToNextColumn();
      }
      // Bottom-align image flush against the bottom grid line of its displaced rows
      const drawY = currentY + (totalImageBlockHeight - drawHeight);

      if (img) {
        ctx.drawImage(img, columnsX[colIndex], drawY, colWidth, drawHeight);
      } else {
        ctx.fillStyle = '#f3f4f6';
        ctx.fillRect(columnsX[colIndex], drawY, colWidth, drawHeight);
        ctx.lineWidth = 4;
        ctx.strokeStyle = '#d1d5db';
        ctx.strokeRect(columnsX[colIndex] + 10, drawY + 10, colWidth - 20, drawHeight - 20);
        ctx.lineWidth = 2;
        ctx.beginPath();
        ctx.moveTo(columnsX[colIndex] + 10, drawY + 10);
        ctx.lineTo(columnsX[colIndex] + colWidth - 10, drawY + drawHeight - 10);
        ctx.moveTo(columnsX[colIndex] + colWidth - 10, drawY + 10);
        ctx.lineTo(columnsX[colIndex] + 10, drawY + drawHeight - 10);
        ctx.stroke();
        ctx.font = 'bold 24px "Arimo", sans-serif';
        ctx.fillStyle = '#9ca3af';
        ctx.textAlign = 'center';
        ctx.fillText('Image Asset Placeholder', columnsX[colIndex] + colWidth / 2, drawY + drawHeight / 2);
        ctx.textAlign = 'left';
      }
      currentY += totalImageBlockHeight;
      currentPageTextParts.push(`{{IMAGE: ${targetUrl}}}`);
    } else if (block.type === 'template_block' && block.templateNum === 1) {
      const targetUrl = block.url;
      let img = null;
      if (targetUrl && targetUrl.trim().length > 0) {
        img = await loadImage(targetUrl);
      }
      let imgHeight = colWidth / 0.625;
      if (img && img.width > 0 && img.height > 0) {
        imgHeight = colWidth * (img.height / img.width);
      } else if (block.dims && block.dims.aspectRatio && block.dims.aspectRatio > 0) {
        imgHeight = colWidth / block.dims.aspectRatio;
      } else if (block.dims && block.dims.width && block.dims.height && block.dims.width > 0 && block.dims.height > 0) {
        imgHeight = colWidth * (block.dims.height / block.dims.width);
      }
      const fontSize = 40;
      const fontName = 'Arimo';
      const captionStep = gridStepForFontSize(fontSize);
      const linesToDraw = wrapText(_toVisualDisplayTextJS(block.content), fontSize, fontName, false, false);
      const totalTextHeight = linesToDraw.length * captionStep;

      if (block.targetRow !== null && block.targetRow !== undefined) {
        let targetYBottom = GRID_TOP + block.targetRow * ROW_HEIGHT;
        let targetYTop = targetYBottom - imgHeight;
        if (currentY > targetYTop || targetYBottom + totalTextHeight > maxY) {
          advanceToNextColumn();
          targetYBottom = GRID_TOP + block.targetRow * ROW_HEIGHT;
          targetYTop = targetYBottom - imgHeight;
        }
        if (img) {
          ctx.drawImage(img, columnsX[colIndex], targetYTop, colWidth, imgHeight);
        } else {
          ctx.fillStyle = '#f3f4f6';
          ctx.fillRect(columnsX[colIndex], targetYTop, colWidth, imgHeight);
        }
        let captionY = targetYBottom;
        ctx.font = `${fontSize}px "${fontName}", Arimo, sans-serif`;
        ctx.fillStyle = '#1a1a1a';
        for (let line of linesToDraw) {
          if (captionY + captionStep > maxY) {
            advanceToNextColumn();
            captionY = currentY;
            ctx.font = `${fontSize}px "${fontName}", Arimo, sans-serif`;
            ctx.fillStyle = '#1a1a1a';
          }
          ctx.fillText(line, columnsX[colIndex], captionY + fontSize);
          captionY += captionStep;
        }
        currentY = linesToDraw.length > 0 ? captionY + ROW_HEIGHT : captionY;
      } else {
        const imgRowsNeeded = Math.max(1, Math.ceil(imgHeight / ROW_HEIGHT));
        const imgBlockHeight = imgRowsNeeded * ROW_HEIGHT;
        const totalBlockHeight = imgBlockHeight + totalTextHeight;
        if (currentY + totalBlockHeight > maxY) {
          advanceToNextColumn();
        }
        const imgY = currentY + (imgBlockHeight - imgHeight);
        if (img) {
          ctx.drawImage(img, columnsX[colIndex], imgY, colWidth, imgHeight);
        } else {
          ctx.fillStyle = '#f3f4f6';
          ctx.fillRect(columnsX[colIndex], imgY, colWidth, imgHeight);
        }
        let captionY = currentY + imgBlockHeight;
        ctx.font = `${fontSize}px "${fontName}", Arimo, sans-serif`;
        ctx.fillStyle = '#1a1a1a';
        for (let line of linesToDraw) {
          if (captionY + captionStep > maxY) {
            advanceToNextColumn();
            captionY = currentY;
            ctx.font = `${fontSize}px "${fontName}", Arimo, sans-serif`;
            ctx.fillStyle = '#1a1a1a';
          }
          ctx.fillText(line, columnsX[colIndex], captionY + fontSize);
          captionY += captionStep;
        }
        currentY = linesToDraw.length > 0 ? captionY + ROW_HEIGHT : captionY;
      }
      currentPageTextParts.push(`{{TEMPLATE_1: ${targetUrl} | ${block.content}}}`);
    } else {
      let fontSize, fontName, bold = false, italic = false;
      if (block.type === 'h1') {
        fontSize = 60; fontName = 'Anton'; bold = false;
      } else if (block.type === 'h2') {
        fontSize = 46; fontName = 'Anton'; bold = false;
      } else if (block.type === 'h3') {
        fontSize = 40; fontName = 'Anton'; bold = false;
      } else if (block.type === 'h4') {
        fontSize = 30; fontName = 'Arimo'; bold = false; italic = true;
      } else {
        fontSize = 40; fontName = 'Arimo'; bold = false;
      }
      const step = gridStepForFontSize(fontSize);

      const isBullet = block.type === 'bullet';
      const visualContent = _toVisualDisplayTextJS(block.content);
      const textToWrap = isBullet ? "    " + visualContent : visualContent;
      const linesToDraw = wrapText(textToWrap, fontSize, fontName, bold, italic);
      const canvasFont = `${italic ? 'italic ' : ''}${bold ? 'bold ' : ''}${fontSize}px "${fontName}", Arimo, sans-serif`;
      ctx.font = canvasFont;
      ctx.fillStyle = '#1a1a1a';
      let currentParagraphRenderedLines = [];
      for (let i = 0; i < linesToDraw.length; i++) {
        const line = linesToDraw[i];
        if (currentY + step > maxY) {
          if (currentParagraphRenderedLines.length > 0) {
            currentPageTextParts.push(currentParagraphRenderedLines.join(' '));
            currentParagraphRenderedLines = [];
          }
          advanceToNextColumn();
          ctx.font = canvasFont;
          ctx.fillStyle = '#1a1a1a';
        }
        const isLastLine = i === linesToDraw.length - 1;
        if (!isLastLine && block.type === 'text' && linesToDraw.length > 1) {
          const words = line.split(' ');
          if (words.length > 1) {
            let wordsWidth = 0;
            for (let word of words) wordsWidth += ctx.measureText(word).width;
            const wordSpacing = (colWidth - wordsWidth) / (words.length - 1);
            let currentX = columnsX[colIndex];
            for (let word of words) {
              ctx.fillText(word, currentX, currentY + fontSize);
              currentX += ctx.measureText(word).width + wordSpacing;
            }
          } else {
            ctx.fillText(line, columnsX[colIndex], currentY + fontSize);
          }
        } else {
          ctx.fillText(line, columnsX[colIndex], currentY + fontSize);
        }
        currentY += step;
        currentParagraphRenderedLines.push(line);
      }
      const suppressTrailingRow = (bIdx + 1 < blocks.length && blocks[bIdx + 1].type === 'no_gap');
      if (!suppressTrailingRow) {
        currentY += ROW_HEIGHT;
      }
      if (block.content && block.content.trim()) {
        if (block.type === 'h1') currentPageTextParts.push('# ' + block.content);
        else if (block.type === 'h2') currentPageTextParts.push('## ' + block.content);
        else if (block.type === 'h3') currentPageTextParts.push('### ' + block.content);
        else if (block.type === 'h4') currentPageTextParts.push('#### ' + block.content);
        else if (block.type === 'bullet') currentPageTextParts.push('* ' + block.content);
        else currentPageTextParts.push(block.content);
      }
    }
  }
  if (currentY > GRID_TOP || colIndex > 0) {
    finalizeCurrentPage();
  }
  return JSON.stringify(pagesResults);
};
globalThis.renderPublisherPages = window.renderPublisherPages;

window.renderPublisherPage = async (text) => {
  const multiJson = await window.renderPublisherPages(text);
  const pages = JSON.parse(multiJson);
  if (pages && pages.length > 0) {
    return JSON.stringify(pages[0]);
  }
  return JSON.stringify({ original: '', list: '', grid: '' });
};
globalThis.renderPublisherPage = window.renderPublisherPage;

// Lightweight single-sheet in-memory canvas preview renderer (0 WebP encoding, 0 uploads).
window.__bqopdPreviewImageCache = window.__bqopdPreviewImageCache || new Map();

window.renderSheetPreviewToCanvas = async (canvasId, sheetJson) => {
  let canvas = document.getElementById(canvasId);
  if (!canvas || !(canvas instanceof HTMLCanvasElement)) {
    for (let attempt = 0; attempt < 10; attempt++) {
      await new Promise((resolve) => requestAnimationFrame(resolve));
      canvas = document.getElementById(canvasId);
      if (canvas && canvas instanceof HTMLCanvasElement) break;
    }
  }
  if (!canvas || !(canvas instanceof HTMLCanvasElement)) return;

  const sheet = typeof sheetJson === 'string' ? JSON.parse(sheetJson) : sheetJson;
  if (!sheet) return;

  const nextToken = String((parseInt(canvas.dataset.renderToken || '0', 10) || 0) + 1);
  canvas.dataset.renderToken = nextToken;

  const sheetWidth = Number(sheet.width) || 2000;
  const sheetHeight = Number(sheet.height) || 3200;
  const targetWidth = 1000;
  const targetHeight = Math.round((targetWidth / sheetWidth) * sheetHeight);

  if (canvas.width !== targetWidth || canvas.height !== targetHeight) {
    canvas.width = targetWidth;
    canvas.height = targetHeight;
  }

  try {
    if (document.fonts && document.fonts.load) {
      await Promise.race([
        Promise.all([
          document.fonts.load('60px "Anton"'),
          document.fonts.load('40px "Arimo"'),
          document.fonts.load('italic 30px "Arimo"'),
          document.fonts.ready,
        ]),
        new Promise((resolve) => setTimeout(resolve, 1500)),
      ]);
    }
  } catch (_) {}

  if (canvas.dataset.renderToken !== nextToken) return;

  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  const scaleX = targetWidth / sheetWidth;
  const scaleY = targetHeight / sheetHeight;

  ctx.save();
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, targetWidth, targetHeight);
  ctx.scale(scaleX, scaleY);

  const commands = Array.isArray(sheet.commands) ? sheet.commands : [];

  function loadPreviewImage(url) {
    if (!url || typeof url !== 'string' || !url.trim()) return Promise.resolve(null);
    const cache = window.__bqopdPreviewImageCache;
    if (cache.has(url)) {
      return Promise.resolve(cache.get(url));
    }
    return new Promise((resolve) => {
      const img = new Image();
      let settled = false;
      const done = (res) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (res) {
          if (cache.size > 40) {
            const firstKey = cache.keys().next().value;
            cache.delete(firstKey);
          }
          cache.set(url, res);
        }
        resolve(res);
      };
      const timer = setTimeout(() => done(null), 3500);
      if (url.startsWith('http://') || url.startsWith('https://')) {
        img.crossOrigin = 'anonymous';
      }
      img.onload = () => done(img);
      img.onerror = () => done(null);
      img.src = url;
    });
  }

  // Preload any images referenced on this single sheet in parallel
  const imageUrls = Array.from(
    new Set(
      commands
        .filter((c) => c && c.type === 'image' && c.url)
        .map((c) => String(c.url))
    )
  );
  const loadedImages = new Map();
  if (imageUrls.length > 0) {
    const results = await Promise.all(imageUrls.map((u) => loadPreviewImage(u)));
    imageUrls.forEach((u, idx) => {
      if (results[idx]) loadedImages.set(u, results[idx]);
    });
  }

  if (canvas.dataset.renderToken !== nextToken) {
    ctx.restore();
    return;
  }

  // Re-clear white background in case async image load finished after a partial frame
  ctx.save();
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, targetWidth, targetHeight);
  ctx.restore();

  for (const cmd of commands) {
    if (!cmd || !cmd.type) continue;
    if (cmd.type === 'rect') {
      const x = Number(cmd.x) || 0;
      const y = Number(cmd.y) || 0;
      const w = Number(cmd.width) || 0;
      const h = Number(cmd.height) || 0;
      if (cmd.fillColor) {
        ctx.fillStyle = cmd.fillColor;
        ctx.fillRect(x, y, w, h);
      }
      if (cmd.borderColor && Number(cmd.borderWidth) > 0) {
        const bw = Number(cmd.borderWidth);
        ctx.strokeStyle = cmd.borderColor;
        ctx.lineWidth = bw;
        ctx.strokeRect(x + bw / 2, y + bw / 2, w - bw, h - bw);
      }
    } else if (cmd.type === 'rule') {
      ctx.beginPath();
      ctx.strokeStyle = cmd.strokeColor || '#000000';
      ctx.lineWidth = Number(cmd.strokeWidth) || 3;
      ctx.moveTo(Number(cmd.x1) || 0, Number(cmd.y1) || 0);
      ctx.lineTo(Number(cmd.x2) || 0, Number(cmd.y2) || 0);
      ctx.stroke();
    } else if (cmd.type === 'image') {
      const x = Number(cmd.x) || 0;
      const y = Number(cmd.y) || 0;
      const w = Number(cmd.width) || 0;
      const h = Number(cmd.height) || 0;
      const img = loadedImages.get(String(cmd.url || ''));
      if (img && img.naturalWidth > 0 && img.naturalHeight > 0) {
        const imgAspect = img.naturalWidth / img.naturalHeight;
        const boxAspect = w > 0 && h > 0 ? w / h : imgAspect;
        let drawW = w;
        let drawH = h;
        let drawX = x;
        let drawY = y;
        if (cmd.fit === 'contain') {
          if (imgAspect > boxAspect) {
            drawH = w / imgAspect;
            drawY = y + (h - drawH);
          } else {
            drawW = h * imgAspect;
            drawX = x + (w - drawW) / 2;
          }
        }
        ctx.drawImage(img, drawX, drawY, drawW, drawH);
      } else {
        ctx.fillStyle = '#f1f5f9';
        ctx.fillRect(x, y, w, h);
        ctx.strokeStyle = '#cbd5e1';
        ctx.lineWidth = 2;
        ctx.strokeRect(x, y, w, h);
      }
    } else if (cmd.type === 'text') {
      const text = String(cmd.text || '');
      const x = Number(cmd.x) || 0;
      const y = Number(cmd.y) || 0;
      const fontSize = Number(cmd.fontSize) || 40;
      const fontFamily = cmd.fontFamily || 'Arimo';
      const bold = cmd.isBold === true;
      const italic = cmd.isItalic === true;
      ctx.font = `${italic ? 'italic ' : ''}${bold ? 'bold ' : ''}${fontSize}px "${fontFamily}", Arimo, sans-serif`;
      ctx.fillStyle = cmd.color || '#1a1a1a';
      const baselineY = y + fontSize;
      if (cmd.textAlign === 'justify') {
        const words = text.split(' ').filter((w) => w.length > 0);
        if (words.length > 1) {
          let wordsWidth = 0;
          for (const word of words) wordsWidth += ctx.measureText(word).width;
          const colWidth = 608;
          const ws = Math.max(0, (colWidth - wordsWidth) / (words.length - 1));
          let cursorX = x;
          for (const word of words) {
            ctx.fillText(word, cursorX, baselineY);
            cursorX += ctx.measureText(word).width + ws;
          }
        } else {
          ctx.fillText(text, x, baselineY);
        }
      } else {
        ctx.fillText(text, x, baselineY);
      }
    }
  }

  ctx.restore();
};
globalThis.renderSheetPreviewToCanvas = window.renderSheetPreviewToCanvas;

window.renderMapCoverPage = async (configJson) => {
  console.log('[renderMapCoverPage] Generating clean Google Maps cover with standard pins...');
  const config = typeof configJson === 'string' ? JSON.parse(configJson) : configJson;
  const center = config.center || { lat: 43.8396, lng: -91.2436, address: "La Crosse, WI" };
  const letters = Array.isArray(config.letters) ? config.letters : [];
  const folioTitle = config.title || `Letters near ${center.address}`;
  const shortCode = (config.shortCode || "").toString().trim();
  const apiKey = (window.firebaseConfig && window.firebaseConfig.apiKey) || "";

  const canvas = document.createElement('canvas');
  canvas.width = 2000;
  canvas.height = 3200;
  const ctx = canvas.getContext('2d');

  ctx.fillStyle = '#e5e3df';
  ctx.fillRect(0, 0, 2000, 3200);

  const allCoords = [];
  if (center.lat != null && center.lng != null) {
    allCoords.push({ lat: Number(center.lat), lng: Number(center.lng), isCenter: true });
  }
  letters.forEach((l) => {
    const lat = parseFloat(l.lat);
    const lng = parseFloat(l.lng);
    if (!isNaN(lat) && !isNaN(lng)) {
      allCoords.push({
        lat: lat,
        lng: lng,
        isCenter: false
      });
    }
  });

  if (allCoords.length === 0) {
    allCoords.push({ lat: 43.8396, lng: -91.2436, isCenter: true });
  }

  let minLat = allCoords[0].lat, maxLat = allCoords[0].lat;
  let minLng = allCoords[0].lng, maxLng = allCoords[0].lng;
  allCoords.forEach(c => {
    if (c.lat < minLat) minLat = c.lat;
    if (c.lat > maxLat) maxLat = c.lat;
    if (c.lng < minLng) minLng = c.lng;
    if (c.lng > maxLng) maxLng = c.lng;
  });

  const latSpan = Math.max(0.02, maxLat - minLat);
  const lngSpan = Math.max(0.02, maxLng - minLng);
  minLat -= latSpan * 0.20;
  maxLat += latSpan * 0.20;
  minLng -= lngSpan * 0.20;
  maxLng += lngSpan * 0.20;

  const centerLat = (minLat + maxLat) / 2;
  const centerLng = (minLng + maxLng) / 2;

  function latToRad(lat) {
    const sin = Math.sin(lat * Math.PI / 180);
    return Math.log((1 + sin) / (1 - sin)) / 2;
  }

  const TILE_SIZE = 512;

  function calculateZoom() {
    const latFraction = (latToRad(maxLat) - latToRad(minLat)) / Math.PI;
    const lngFraction = (maxLng - minLng) / 360;
    const latZoom = Math.floor(Math.log(3200 / TILE_SIZE / Math.max(0.0001, latFraction)) / Math.LN2);
    const lngZoom = Math.floor(Math.log(2000 / TILE_SIZE / Math.max(0.0001, lngFraction)) / Math.LN2);
    return Math.max(4, Math.min(14, Math.min(latZoom, lngZoom)));
  }

  const zoom = calculateZoom();

  function projectToWorld(lat, lng, z) {
    const scale = TILE_SIZE * Math.pow(2, z);
    const x = (lng + 180) / 360 * scale;
    const sin = Math.sin(lat * Math.PI / 180);
    const y = (0.5 - Math.log((1 + sin) / (1 - sin)) / (4 * Math.PI)) * scale;
    return { x: x, y: y };
  }

  const centerWorld = projectToWorld(centerLat, centerLng, zoom);
  const originX = centerWorld.x - 1000;
  const originY = centerWorld.y - 1600;

  let mapLoaded = false;
  try {
    const fnPayload = {
      markers: allCoords.map(c => ({ lat: c.lat, lng: c.lng, isCenter: c.isCenter })),
      center: `${centerLat},${centerLng}`,
      zoom: zoom,
      width: 400,
      height: 640,
      scale: 2
    };
    const fns = await window.ensureFirebaseFunctions();
    const fnResult = await fns.httpsCallable('fetch_static_map', { timeout: 60000 })(fnPayload);
    if (fnResult && fnResult.data && fnResult.data.status === 'success' && fnResult.data.data_url) {
      await new Promise((resolve) => {
        const img = new Image();
        img.onload = () => {
          ctx.drawImage(img, 0, 0, 2000, 3200);
          mapLoaded = true;
          resolve();
        };
        img.onerror = () => resolve();
        img.src = fnResult.data.data_url;
      });
    }
  } catch (_) {}

  if (!mapLoaded) {
    const tileCount = Math.pow(2, zoom);
    const minTileX = Math.floor(originX / TILE_SIZE);
    const maxTileX = Math.floor((originX + 2000) / TILE_SIZE);
    const minTileY = Math.max(0, Math.floor(originY / TILE_SIZE));
    const maxTileY = Math.min(tileCount - 1, Math.floor((originY + 3200) / TILE_SIZE));

    const subdomains = ['a', 'b', 'c', 'd'];
    const tilePromises = [];

    for (let tx = minTileX; tx <= maxTileX; tx++) {
      const wrappedTx = ((tx % tileCount) + tileCount) % tileCount;
      for (let ty = minTileY; ty <= maxTileY; ty++) {
        const sub = subdomains[Math.abs(tx + ty) % subdomains.length];
        const tileUrl = `https://${sub}.basemaps.cartocdn.com/rastertiles/voyager/${zoom}/${wrappedTx}/${ty}@2x.png`;
        const destX = tx * TILE_SIZE - originX;
        const destY = ty * TILE_SIZE - originY;

        tilePromises.push(new Promise((resolve) => {
          const tImg = new Image();
          tImg.crossOrigin = "anonymous";
          tImg.onload = () => {
            ctx.drawImage(tImg, destX, destY, TILE_SIZE, TILE_SIZE);
            resolve();
          };
          tImg.onerror = () => resolve();
          tImg.src = tileUrl;
        }));
      }
    }
    await Promise.all(tilePromises);
  }

  function drawPin(x, y, isCenter) {
    ctx.save();
    const scale = isCenter ? 1.25 : 1.0;
    const radius = 28 * scale;
    const pinHeight = 58 * scale;
    const headY = y - pinHeight;

    ctx.beginPath();
    ctx.ellipse(x + 4 * scale, y + 2 * scale, 15 * scale, 6.5 * scale, 0, 0, Math.PI * 2);
    ctx.fillStyle = 'rgba(0, 0, 0, 0.3)';
    ctx.fill();

    ctx.beginPath();
    ctx.arc(x, headY, radius, Math.PI * 0.18, Math.PI * 0.82, true);
    ctx.lineTo(x, y);
    ctx.closePath();

    ctx.fillStyle = isCenter ? '#b71c1c' : '#ea4335';
    ctx.fill();
    ctx.lineWidth = 3.5 * scale;
    ctx.strokeStyle = '#ffffff';
    ctx.stroke();

    if (isCenter) {
      ctx.beginPath();
      ctx.arc(x, headY, radius * 0.52, 0, Math.PI * 2);
      ctx.fillStyle = '#ffebee';
      ctx.fill();

      ctx.beginPath();
      ctx.arc(x, headY, radius * 0.24, 0, Math.PI * 2);
      ctx.fillStyle = '#b71c1c';
      ctx.fill();
    } else {
      ctx.beginPath();
      ctx.arc(x, headY, radius * 0.34, 0, Math.PI * 2);
      ctx.fillStyle = '#761214';
      ctx.fill();
    }

    ctx.restore();
  }

  if (!mapLoaded) {
    allCoords.filter(c => !c.isCenter).forEach(c => {
      const pt = projectToWorld(c.lat, c.lng, zoom);
      drawPin(pt.x - originX, pt.y - originY, false);
    });

    const centerCoord = allCoords.find(c => c.isCenter);
    if (centerCoord) {
      const pt = projectToWorld(centerCoord.lat, centerCoord.lng, zoom);
      drawPin(pt.x - originX, pt.y - originY, true);
    }
  }

  // Outer 11px black plate border matching server compile_map_cover
  ctx.strokeStyle = '#000000';
  ctx.lineWidth = 11;
  ctx.strokeRect(5.5, 5.5, 2000 - 11, 3200 - 11);

  // Draw bottom-left QR code overlay linking to https://bqopd.com/<shortCode>
  if (shortCode) {
    try {
      await _loadExternalScriptOnce(
        'lazy-qrcode-generator',
        'https://cdn.jsdelivr.net/npm/qrcode-generator@1.4.4/qrcode.min.js'
      );
      if (typeof window.qrcode === 'function') {
        const qr = window.qrcode(0, 'M');
        qr.addData(`https://bqopd.com/${shortCode}`);
        qr.make();

        const qrMargin = 48;
        const quietZoneSize = 300;
        const quietZonePad = 30;
        const matrixSize = quietZoneSize - (quietZonePad * 2); // 240px

        const boxX = qrMargin;
        const boxY = 3200 - qrMargin - quietZoneSize; // 2852px
        const matrixX = boxX + quietZonePad; // 78px
        const matrixY = boxY + quietZonePad; // 2882px

        // Solid white quiet-zone background
        ctx.fillStyle = '#ffffff';
        ctx.fillRect(boxX, boxY, quietZoneSize, quietZoneSize);

        // Crisp black QR modules
        const moduleCount = qr.getModuleCount();
        const cellSize = matrixSize / moduleCount;
        ctx.fillStyle = '#000000';
        for (let row = 0; row < moduleCount; row++) {
          for (let col = 0; col < moduleCount; col++) {
            if (qr.isDark(row, col)) {
              const x1 = Math.floor(matrixX + col * cellSize);
              const y1 = Math.floor(matrixY + row * cellSize);
              const x2 = Math.ceil(matrixX + (col + 1) * cellSize);
              const y2 = Math.ceil(matrixY + (row + 1) * cellSize);
              ctx.fillRect(x1, y1, x2 - x1, y2 - y1);
            }
          }
        }
      }
    } catch (qrErr) {
      console.warn('[renderMapCoverPage] QR overlay skipped:', qrErr);
    }
  }

  function getScaledBase64(targetWidth, targetHeight) {
    const scaled = document.createElement('canvas');
    scaled.width = targetWidth;
    scaled.height = targetHeight;
    const sCtx = scaled.getContext('2d');
    sCtx.drawImage(canvas, 0, 0, 2000, 3200, 0, 0, targetWidth, targetHeight);
    return scaled.toDataURL('image/webp', 0.8).split(',')[1];
  }

  const originalBase64 = canvas.toDataURL('image/webp', 0.9).split(',')[1];
  const listBase64 = getScaledBase64(800, 1280);
  const gridBase64 = getScaledBase64(450, 720);

  console.log('[renderMapCoverPage] Successfully finalized clean 2000x3200 map cover with pins.');
  return JSON.stringify({
    original: originalBase64,
    list: listBase64,
    grid: gridBase64,
    text: `Map Cover: ${folioTitle}\nCenter: ${center.address}\nLetters: ${letters.length}`
  });
};
globalThis.renderMapCoverPage = window.renderMapCoverPage;

window.getPlacePredictions = (input) => {
  return window.ensureGoogleMapsPlaces().then(() => new Promise((resolve) => {
    if (typeof google === 'undefined' || !google.maps || !google.maps.places) {
      resolve(JSON.stringify([]));
      return;
    }
    if (google.maps.places.AutocompleteSuggestion && typeof google.maps.places.AutocompleteSuggestion.fetchAutocompleteSuggestions === 'function') {
      google.maps.places.AutocompleteSuggestion.fetchAutocompleteSuggestions({ input: input })
        .then(({ suggestions }) => {
          const results = (suggestions || []).map(s => {
            const pred = s.placePrediction;
            return {
              description: pred.text ? pred.text.toString() : (pred.displayName || ''),
              placeId: pred.placeId || ''
            };
          });
          resolve(JSON.stringify(results));
        })
        .catch(() => {
          _legacyGetPlacePredictions(input, resolve);
        });
      return;
    }
    _legacyGetPlacePredictions(input, resolve);
  })).catch((err) => {
    console.warn('[getPlacePredictions] Maps SDK load failed:', err);
    return JSON.stringify([]);
  });
};

function _legacyGetPlacePredictions(input, resolve) {
  if (typeof google === 'undefined' || !google.maps || !google.maps.places || !google.maps.places.AutocompleteService) {
    resolve(JSON.stringify([]));
    return;
  }
  const service = new google.maps.places.AutocompleteService();
  service.getPlacePredictions({ input: input }, (predictions, status) => {
    if (status !== google.maps.places.PlacesServiceStatus.OK || !predictions) {
      resolve(JSON.stringify([]));
      return;
    }
    const results = predictions.map(p => ({
      description: p.description,
      placeId: p.place_id
    }));
    resolve(JSON.stringify(results));
  });
}

window.initAddressAutocomplete = (inputId, callback) => {
  const input = document.getElementById(inputId);
  if (!input) return;
  if (typeof google === 'undefined' || !google.maps || !google.maps.places) {
    window.ensureGoogleMapsPlaces().then(() => {
      window.initAddressAutocomplete(inputId, callback);
    }).catch((err) => {
      console.warn('[initAddressAutocomplete] Failed to lazy-load Google Maps Places SDK:', err);
    });
    return;
  }
  if (input._autocompleteBound) return;
  input._autocompleteBound = true;

  if (typeof google.maps.places.PlaceAutocompleteElement !== 'undefined') {
    try {
      const pac = new google.maps.places.PlaceAutocompleteElement();
      pac.style.width = '100%';
      pac.style.boxSizing = 'border-box';

      const handleSelect = async (event) => {
        let address = '';
        if (event.placePrediction && typeof event.placePrediction.toPlace === 'function') {
          const place = event.placePrediction.toPlace();
          await place.fetchFields({ fields: ['formattedAddress', 'displayName'] });
          address = place.formattedAddress || place.displayName || '';
        } else if (event.place) {
          if (typeof event.place.fetchFields === 'function') {
            await event.place.fetchFields({ fields: ['formattedAddress', 'displayName'] });
            address = event.place.formattedAddress || event.place.displayName || '';
          } else {
            address = event.place.formatted_address || event.place.formattedAddress || '';
          }
        }
        if (address) {
          input.value = address;
          input.dispatchEvent(new Event('input', { bubbles: true }));
          callback(address);
        }
      };

      pac.addEventListener('gmp-select', handleSelect);
      pac.addEventListener('gmp-placeselect', handleSelect);

      if (input.parentNode) {
        input.style.display = 'none';
        input.parentNode.insertBefore(pac, input.nextSibling);
        return;
      }
    } catch (e) {
      console.warn('[initAddressAutocomplete] PlaceAutocompleteElement fallback to Autocomplete:', e);
    }
  }

  const autocomplete = new google.maps.places.Autocomplete(input, {
    fields: ['formatted_address']
  });
  autocomplete.addListener('place_changed', () => {
    const place = autocomplete.getPlace();
    if (place && place.formatted_address) {
      callback(place.formatted_address);
    }
  });
};

window.geocodeAddress = async (address) => {
  if (!address || typeof address !== 'string' || !address.trim()) {
    return null;
  }
  const cleanAddress = address.trim();

  if (typeof firebase !== 'undefined' && typeof firebase.auth === 'function' && firebase.auth().currentUser) {
    try {
      const fns = await window.ensureFirebaseFunctions();
      const result = await fns.httpsCallable('geocode_address', { timeout: 60000 })({ address: cleanAddress });
      if (result && result.data && result.data.status === 'success') {
        return JSON.stringify(result.data);
      }
    } catch (e) {
      console.warn('[geocodeAddress] Server callable geocode_address failed:', e);
    }
  }

  try {
    await window.ensureGoogleMapsPlaces();
  } catch (e) {
    console.warn('[geocodeAddress] Failed to lazy-load Maps SDK for client fallback:', e);
  }

  if (typeof google !== 'undefined' && google.maps && google.maps.Geocoder) {
    try {
      const googleResult = await new Promise((resolve) => {
        const geocoder = new google.maps.Geocoder();
        geocoder.geocode({ address: cleanAddress }, (results, status) => {
          if (status === 'OK' && results && results.length > 0) {
            const loc = results[0].geometry.location;
            resolve(JSON.stringify({ lat: loc.lat(), lng: loc.lng() }));
          } else {
            console.warn('[geocodeAddress] Google Geocoder status:', status, 'for address:', cleanAddress);
            resolve(null);
          }
        });
      });
      if (googleResult) return googleResult;
    } catch (e) {
      console.warn('[geocodeAddress] Google Geocoder threw:', e);
    }
  }

  return null;
};

window.renderEntityMap = (containerId, markersJson) => {
  if (typeof google === 'undefined' || !google.maps || !google.maps.Map) {
    window.ensureGoogleMapsPlaces().then(() => {
      window.renderEntityMap(containerId, markersJson);
    }).catch((err) => {
      console.error('[renderEntityMap] Failed to lazy-load Google Maps SDK:', err);
    });
    return;
  }
  const container = document.getElementById(containerId);
  if (!container) return;
  let markersData = [];
  try {
    markersData = JSON.parse(markersJson);
  } catch (e) {
    console.error('[renderEntityMap] Error parsing JSON:', e);
    return;
  }
  const map = new google.maps.Map(container, {
    zoom: 3,
    center: { lat: 39.8283, lng: -98.5795 },
    disableDefaultUI: true,
    zoomControl: true,
  });
  if (!markersData || markersData.length === 0) return;
  const bounds = new google.maps.LatLngBounds();
  markersData.forEach((m) => {
    const pos = { lat: m.lat, lng: m.lng };
    const marker = new google.maps.Marker({
      position: pos,
      map: map,
      title: m.title,
    });
    const infoWindow = new google.maps.InfoWindow({
      content: `<div style="padding:4px; font-family: sans-serif; font-size: 13px;"><b>${m.title}</b>${m.subtitle ? `<br/><small>${m.subtitle}</small>` : ''}</div>`
    });
    marker.addListener('click', () => {
      infoWindow.open(map, marker);
    });
    bounds.extend(pos);
  });
  map.fitBounds(bounds);
  if (markersData.length === 1) {
    map.setZoom(12);
  }
};