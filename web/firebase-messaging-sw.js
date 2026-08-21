importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');

firebase.initializeApp({
    apiKey: 'AIzaSyCjVhFbqD1V73vx6Mq69NsqMsRdTyMEPHo',
    authDomain: 'dayli-app.firebaseapp.com',
    projectId: 'dayli-app',
    storageBucket: 'dayli-app.firebasestorage.app',
    messagingSenderId: '934907951292',
    appId: '1:934907951292:web:f788feb4d0bca5c2d4f8b9',
    measurementId: 'G-D3NN7S1BJ0',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
    console.log('[firebase-messaging-sw.js] Background message:', payload);

    const title =
        payload.notification?.title ||
        payload.data?.title ||
        'Dayli';

    const options = {
        body:
            payload.notification?.body ||
            payload.data?.body ||
            'You have a new notification',
        icon: '/icons/Icon-192.png',
        data: payload.data || {},
    };

    self.registration.showNotification(title, options);
});