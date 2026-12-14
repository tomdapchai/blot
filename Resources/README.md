# Resources

`AppIcon.icns` is optional. Without it the app shows the generic application
icon. To add one: create a 1024×1024 PNG, then

    mkdir Blot.iconset
    sips -z 512 512 icon.png --out Blot.iconset/icon_512x512.png
    iconutil -c icns Blot.iconset -o Resources/AppIcon.icns

`build.sh` copies the file when it exists.
