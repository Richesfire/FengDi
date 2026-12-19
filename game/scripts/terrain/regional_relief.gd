extends RefCounted
## 关中、太行的实测区域栅格。主线程完成加载与坏点修正，地块线程只读。
const FADE_KM := 10.0
var _data := PackedByteArray()
var _width := 0
var _height := 0
var west := 0.0
var east := 0.0
var north := 0.0
var south := 0.0


func setup(path: String, fixes: Dictionary) -> bool:
	if not FileAccess.file_exists(path) or not FileAccess.file_exists(path+".json"):
		return false
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(path+".json"))
	if not meta is Dictionary or fixes.is_empty():
		return false
	_width = int(meta.get("w",0))
	_height = int(meta.get("h",0))
	west = float(meta.get("lon0",0))
	east = float(meta.get("lon1",0))
	north = float(meta.get("lat0",0))
	south = float(meta.get("lat1",0))
	if _width < 2 or _height < 2 or north <= south or west >= east:
		return false
	if FileAccess.get_size(path) != 2*_width*_height or FileAccess.get_sha256(path) != fixes.get("sha256",""):
		return false
	_data = FileAccess.get_file_as_bytes(path)
	if _data.size() != 2*_width*_height:
		return false
	for row in fixes.samples:
		if not row is Array or row.size()!=2 or int(row[0])<0 or int(row[0])>=_width*_height:
			return false
		_data.encode_u16(int(row[0])*2,int(row[1]))
	print("[地形] 区域高程 ",path.get_file()," ",_width,"×",_height," 修正 ",fixes.samples.size()," 点")
	return true


func weight(lon: float, lat: float) -> float:
	if lon <= west or lon >= east or lat <= south or lat >= north:
		return 0.0
	var dx := minf(lon-west,east-lon)*111.32*cos(deg_to_rad(lat))
	var dy := minf(lat-south,north-lat)*110.54
	return smoothstep(0.0,FADE_KM,minf(dx,dy))


func sample(lon: float, lat: float) -> float:
	var x := clampf((lon-west)*_width/(east-west)-0.5,0.0,_width-1.0)
	var y := clampf((north-lat)*_height/(north-south)-0.5,0.0,_height-1.0)
	var i := mini(floori(x),_width-2)
	var j := mini(floori(y),_height-2)
	var a := (j*_width+i)*2
	var b := a+_width*2
	var top := lerpf(_data.decode_u16(a),_data.decode_u16(a+2),x-i)
	var bottom := lerpf(_data.decode_u16(b),_data.decode_u16(b+2),x-i)
	return lerpf(top,bottom,y-j)*(20000.0/65535.0)-11000.0
