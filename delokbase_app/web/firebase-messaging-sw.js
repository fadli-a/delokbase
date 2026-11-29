// Shows Delokbase push notifications while the web app is closed or in the
// background. Foreground messages are handled by the app (a toast).
// Keep the SDK version in step with firebase_core_web's JS SDK.
importScripts('https://www.gstatic.com/firebasejs/13.3.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.3.0/firebase-messaging-compat.js');

// Public web app config (the same values ship in lib/firebase_options.dart).
firebase.initializeApp({
  apiKey: 'AIzaSyBRxyMmjvo1EXGET58MA6U7XqD-Oq-rA8Q',
  appId: '1:975328050443:web:e7540c4f2f830dc8e0360e',
  messagingSenderId: '975328050443',
  projectId: 'delokbase',
  authDomain: 'delokbase.firebaseapp.com',
  storageBucket: 'delokbase.firebasestorage.app',
});

// Messages with a `notification` block are displayed by the SDK itself.
firebase.messaging();

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil(
    clients.matchAll({type: 'window', includeUncontrolled: true}).then(list => {
      const open = list.find(c => 'focus' in c);
      return open ? open.focus() : clients.openWindow('/');
    }),
  );
});
