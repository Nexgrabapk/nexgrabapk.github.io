# Built-in Tor (tor-android / jtorctl) - JNI aur reflection se chalti hain
-keep class org.torproject.** { *; }
-keep class net.freehaven.tor.control.** { *; }
-dontwarn org.torproject.**
-dontwarn net.freehaven.tor.control.**
