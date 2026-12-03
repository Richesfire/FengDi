@echo off
rem 打开 QGIS 并载入：地图底图 + 河道
set QGIS=C:\Program Files\QGIS 3.44.15\bin\qgis-ltr-bin.exe
set DATA=%~dp0artifacts\qgis
start "" "%QGIS%" "%DATA%\map_base.png" "%DATA%\rivers.geojson"
