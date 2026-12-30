#!/system/bin/sh
# Android starts an added app through this when the app has a wrap. property (svc/apps.sh). It runs as the app, with
#   /system/bin/app_process /system/bin --application --nice-name=<app> com.android.internal.os.WrapperInit <pipe> <sdk> ...
# and puts one class in front of WrapperInit. In any other case the app starts as Android meant it to.
J=/data/gen5w.eth/app.jar
if [ "$5" = com.android.internal.os.WrapperInit ] && [ -r $J ]; then
    p=$1 dir=$2 app=$3 name=$4
    shift 5
    export CLASSPATH=$J
    exec "$p" "$dir" "$app" "$name" gen5w.ethernet.Front "$@"
fi
exec "$@"
