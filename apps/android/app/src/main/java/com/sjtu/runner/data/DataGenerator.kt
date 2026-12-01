package com.sjtu.runner.data

import com.sjtu.runner.network.PointRules
import com.sjtu.runner.utils.GpsUtil
import java.util.Locale
import java.util.UUID
import kotlin.math.*
import kotlin.random.Random

typealias LngLat = Pair<Double, Double>
enum class LogLevel { INFO, WARN, ERROR, SUCCESS }
data class TrackSample(val longitude: Double, val latitude: Double, val timeMs: Long)
data class RunOutcome(
    val payload: List<Map<String, Any>>, val distanceM: Double, val durationSec: Int,
    val pointCount: Int, val segmentCount: Int, val maxSegmentM: Double, val jumpCount: Int,
    val startEndDistanceM: Double, val samples: List<TrackSample>, val paceMinPerKm: Double
)

/** Research simulation v2; model parameters do not identify the cause of missing GNSS callbacks. */
object DataGenerator {
    const val JUMP_THRESHOLD_M = 150.0
    private class Noise(seed: Long) {
        private var state = Math.floorMod(seed, 2_147_483_646L) + 1
        fun unit(): Double { state = state * 48_271 % 2_147_483_647; return state / 2_147_483_647.0 }
        fun range(lo: Double, hi: Double) = lo + (hi - lo) * unit()
        fun normal() = sqrt(-2.0 * ln(unit())) * cos(2.0 * PI * unit())
    }
    private data class XY(val x: Double, val y: Double) {
        fun mix(b: XY, f: Double) = XY(x + (b.x - x) * f, y + (b.y - y) * f)
        fun distance(b: XY) = hypot(b.x - x, b.y - y)
    }
    private class Path(rawInput: List<XY>, radius: Double) {
        val vertices: List<XY>
        val cumulative: List<Double>
        val length: Double
        init {
            val raw = rawInput.toMutableList()
            if (raw.first().distance(raw.last()) < 0.01) raw.removeAt(raw.lastIndex)
            val rounded = mutableListOf<XY>()
            for (i in raw.indices) {
                val a = raw[(i + raw.size - 1) % raw.size]; val b = raw[i]; val c = raw[(i + 1) % raw.size]
                val ab = a.distance(b); val bc = b.distance(c)
                val dot = ((b.x-a.x)*(c.x-b.x)+(b.y-a.y)*(c.y-b.y))/(ab*bc)
                if (dot < cos(PI/12.0) && dot > -0.98) {
                    val trim = min(radius, min(ab*0.45, bc*0.45))
                    val pre = b.mix(a, trim/ab); val post = b.mix(c, trim/bc)
                    for (k in 0..8) { val f=k/8.0; rounded.add(pre.mix(b,f).mix(b.mix(post,f),f)) }
                } else rounded.add(b)
            }
            rounded.add(rounded.first())
            val clean = mutableListOf(rounded.first())
            rounded.drop(1).forEach { if (clean.last().distance(it)>0.001) clean.add(it) }
            vertices = clean
            val acc = mutableListOf(0.0)
            clean.zipWithNext { a,b -> acc.add(acc.last()+a.distance(b)) }
            cumulative = acc; length = acc.last()
            require(length >= 1.0) { "路线长度不足 1 m" }
        }
        fun at(position: Double): XY {
            val s = ((position % length)+length)%length
            var lo=0; var hi=cumulative.size
            while (lo<hi) { val mid=(lo+hi)/2; if (cumulative[mid]<=s) lo=mid+1 else hi=mid }
            val i=(lo-1).coerceIn(0,vertices.size-2)
            return vertices[i].mix(vertices[i+1],(s-cumulative[i])/(cumulative[i+1]-cumulative[i]))
        }
        fun tangent(s: Double, dir: Double): XY {
            val a=at(s-dir*0.5); val b=at(s+dir*0.5); val d=a.distance(b)
            if (d>=0.2) return XY((b.x-a.x)/d,(b.y-a.y)/d)
            val wrapped=((s%length)+length)%length
            var lo=0; var hi=cumulative.size
            while (lo<hi) { val mid=(lo+hi)/2; if (cumulative[mid]<=wrapped) lo=mid+1 else hi=mid }
            val i=(lo-1).coerceIn(0,vertices.size-2)
            val p0=vertices[i]; val p1=vertices[i+1]; val segD=max(p0.distance(p1),1e-9)
            return XY(dir*(p1.x-p0.x)/segD,dir*(p1.y-p0.y)/segD)
        }
    }
    private data class Sample(val p: LngLat, val time: Long, val step: Int, var state: Int = 0)

    /** Standard BD09 -> GCJ02 inverse, independent of the local ENU simulation. */
    fun correct(coordinates: List<LngLat>): List<LngLat> = coordinates.map { (lon,lat) ->
        val x=lon-0.0065; val y=lat-0.006; val xpi=PI*3000.0/180.0
        val z=hypot(x,y)-0.00002*sin(y*xpi); val theta=atan2(y,x)-0.000003*cos(x*xpi)
        z*cos(theta) to z*sin(theta)
    }
    fun routeDistance(coordinates: List<LngLat>): Double = coordinates.zipWithNext { a,b -> distance(a,b) }.sum()
    fun correctedRouteDistance(coordinates: List<LngLat>) = routeDistance(correct(coordinates))
    private fun distance(a: LngLat,b: LngLat) = GpsUtil.haversineDistance(a.second,a.first,b.second,b.first)
    private fun classify(samples: List<Sample>, rules: PointRules): Int {
        if (samples.size<3) return 0
        val win=samples.takeLast(20); val d=win.zipWithNext { a,b -> distance(a.p,b.p) }.sum()
        if (d<1.0) return 1
        val pace=(win.last().time-win.first().time)/d
        return if (pace>rules.spmax) 1 else if (pace<rules.spmin) 2 else 0
    }
    private fun point(p: Sample): Map<String,Any> = mapOf(
        "latLng" to mapOf("latitude" to p.p.second,"longitude" to p.p.first),
        "location" to "${fmt(p.p.first)},${fmt(p.p.second)}", "locatetime" to p.time, "step" to p.step)
    private fun fmt(v: Double) = String.format(Locale.ROOT,"%.7f",v).trimEnd('0').trimEnd('.')
    private fun track(samples: List<Sample>, state: Int, stop: Boolean=false): Map<String,Any> = mapOf(
        "counts" to samples.size, "distance" to (0.01+samples.zipWithNext { a,b -> distance(a.p,b.p) }.sum()),
        "duration" to ((samples.last().time-samples.first().time)/1000).toInt(),
        "points" to samples.map(::point), "status" to (if (stop) "stop" else if (state==0) "normal" else "invalid"),
        "trid" to UUID.randomUUID().toString(), "tstate" to state)

    @Suppress("UNUSED_PARAMETER") // Kept for source compatibility; v2 samples a 1 Hz physical grid.
    fun generate(
        coordinates: List<LngLat>, userId: String, targetDistanceM: Double, startTimeMs: Long,
        intervalSeconds: Int = 3, rules: PointRules = PointRules(9,180,540),
        truncateToTarget: Boolean = true, seed: Long = Random.nextLong(1,2_147_483_647),
        paceMinSec: Int? = null, paceMaxSec: Int? = null,
        log: (LogLevel,String)->Unit
    ): RunOutcome {
        require(coordinates.size in 2..30_000 && coordinates.all { (x,y)->x.isFinite()&&y.isFinite()&&abs(x)<=180&&abs(y)<=85 }
            && targetDistanceM.isFinite() && targetDistanceM in 100.0..50_000.0
            && startTimeMs in 0..8_000_000_000_000L && rules.spmin>0 && rules.spmax>=rules.spmin) { "路线、距离、时间或配速规则无效" }
        val hasCustomPace = paceMinSec != null && paceMaxSec != null
        if (hasCustomPace) {
            require(paceMinSec!! in 180..540 && paceMaxSec!! in 180..540 && paceMinSec <= paceMaxSec) {
                "动态配速区间应在 3'00\"–9'00\"/km 之间"
            }
        }
        val target=if (truncateToTarget) targetDistanceM else max(targetDistanceM,correctedRouteDistance(coordinates))
        require(target<=50_000.0) { "完整路线超过模拟距离上限" }
        val low=max(1000.0/rules.spmax+0.15,0.5); val high=min(1000.0/rules.spmin-0.15,5.2)
        require(low<high) { "配速规则没有可用的模拟速度区间" }
        val corrected=correct(coordinates); val origin=corrected.first()
        val scaleY=6_371_000.0*PI/180.0; val scaleX=scaleY*cos(origin.second*PI/180.0)
        val raw=mutableListOf<XY>()
        corrected.forEach { val p=XY((it.first-origin.first)*scaleX,(it.second-origin.second)*scaleY)
            if (raw.isEmpty()||raw.last().distance(p)>=0.01) raw.add(p) }
        require(raw.size>=2) { "路线至少需要两个不同的点" }
        val closed=raw.first().distance(raw.last())<=15.0
        if (!closed) raw.addAll(raw.asReversed().drop(1))
        val rng=Noise(seed); val path=Path(raw,rng.range(3.0,8.0))
        val offset=if (closed) rng.range(0.0,path.length) else rng.range(0.0,min(25.0,path.length/4.0))
        val dir=if (closed&&rng.unit()<0.5) -1.0 else 1.0
        val rawSafeLow = max(1000.0 / rules.spmax + 0.18, 0.5)
        val rawSafeHigh = min(1000.0 / rules.spmin - 0.18, 5.2)
        val safeLow = if (rawSafeLow < rawSafeHigh) rawSafeLow else low
        val safeHigh = if (rawSafeLow < rawSafeHigh) rawSafeHigh else high
        val base: Double
        val drift: Double
        val customEndV: Double?
        if (hasCustomPace) {
            val vSlow = (1000.0 / paceMaxSec!!).coerceIn(safeLow, safeHigh)
            val vFast = (1000.0 / paceMinSec!!).coerceIn(safeLow, safeHigh)
            val vLo = min(vSlow, vFast)
            val vHi = max(vSlow, vFast)
            val span = vHi - vLo
            val vStart = vLo + span * rng.range(0.55, 0.88)
            val fatigueDrop = rng.range(0.035, 0.085)
            val vFloor = min(vStart, max(vLo + 0.08 * span, safeLow + 0.06))
            base = vStart
            drift = 0.0
            customEndV = max(vStart * (1.0 - fatigueDrop), vFloor)
        } else {
            base = rng.range(2.75, 3.55).coerceIn(low, high)
            drift = rng.range(-0.04, 0.03)
            customEndV = null
        }
        val stopGoal=target+rng.range(15.0,60.0)
        val wait=if (rng.unit()<0.3) floor(rng.range(3.0,11.0)) else 0.0
        val warm=floor(rng.range(3.0,8.0)); val cool=floor(rng.range(4.0,9.0)); val coolTarget=rng.range(0.4,0.85)
        val lane=rng.range(-1.8,1.8); val wave=rng.range(200.0,400.0); val amplitude=rng.range(0.4,0.8)
        val alpha=rng.range(0.06,0.10)
        val sigma=if (customEndV != null) rng.range(0.14,0.20) * (base / 3.1).coerceIn(0.75, 1.12) else rng.range(0.14,0.20)
        val cadence=min(rng.range(2.68,2.95),base/1.03-0.24*(base-3.0))
        val lateralSigma=rng.range(0.8,1.4); val forwardSigma=rng.range(0.35,0.7)
        val skip=rng.range(0.22,0.33); val phase=floor(rng.range(0.0,1000.0)).toLong()
        val firstDelay=if (rng.unit()<0.3) floor(rng.range(150.0,320.0)+0.5).toLong() else 0L
        val turnCoeff=rng.range(0.12,0.22); val slow=rng.unit()<0.2; val slowAt=rng.range(0.4,0.6)*stopGoal
        val slowFor=floor(rng.range(6.0,13.0))
        val slowSpeed=if (customEndV != null) min(max(rng.range(1.4,1.9), safeLow + 0.04), base * 0.88) else rng.range(1.4,1.9)
        var slowStarted: Double?=null; var cooling: Pair<Double,Double>?=null
        var s=0.0; var v=if (wait>0.0) 0.0 else 0.5; var steps=0.0; var reported=0; var cadenceNoise=0.0; var lateral=0.0; var forward=0.0
        val history=mutableListOf<XY>()
        val samples=mutableListOf<Sample>(); var valid=0.0; var next=0; var lastGap=1
        for (n in 0 until 50_000) {
            val time=n.toDouble()
            if (slow&&slowStarted==null&&s>=slowAt) slowStarted=time
            if (n>0) {
                if (time<=wait) {
                    v=0.0
                } else {
                    val runTime=time-wait
                    if (wait>0.0&&runTime==1.0) v=0.5
                    val progress=min(runTime/warm,1.0); val ramp=progress*progress*(3.0-2.0*progress)
                    val frac = (s / stopGoal).coerceIn(0.0, 1.0)
                    val cruise = if (customEndV != null) base - (base - customEndV) * frac.pow(1.35) else base * (1.0 + drift * frac)
                    var envelope=0.5+(cruise-0.5)*ramp
                    slowStarted?.let { t -> val elapsed=time-t; if (elapsed<slowFor) { val fade=min(min(elapsed/2.0,(slowFor-elapsed)/2.0),1.0); envelope+=(slowSpeed-envelope)*fade } }
                    val stepAlpha=if (cooling!=null) { val (t,startV)=cooling!!; val f=min((time-t)/cool,1.0); val smoothF=f*f*(3.0-2.0*f); envelope=startV+(coolTarget-startV)*smoothF; 0.35 } else alpha
                    val pos=offset+dir*s; val a=path.tangent(pos,dir); val b=path.tangent(pos+dir*5.0,dir)
                    val angle=acos((a.x*b.x+a.y*b.y).coerceIn(-1.0,1.0))
                    val desired=envelope*(1.0-turnCoeff*min(angle/(PI/2.0),1.0))
                    val old=v
                    val vLoClamp = if (customEndV != null && progress >= 1.0 && cooling == null) max(safeLow * 0.90, 0.1) else 0.1
                    val vHiClamp = if (customEndV != null && progress >= 1.0 && cooling == null) min(safeHigh * 1.03, 5.2) else 5.2
                    v=(v+stepAlpha*(desired-v)+sigma*rng.normal()).coerceIn(vLoClamp, vHiClamp); s+=(old+v)/2.0
                    cadenceNoise=0.85*cadenceNoise+0.06*rng.normal()
                    val freq=if (v>=1.8) (cadence+0.24*(v-3.0)+cadenceNoise).coerceIn(2.3,3.3) else if (v>=0.4) 1.4+0.45*v else 0.0
                    steps+=freq; if (rng.unit()>=0.08) reported=floor(steps).toInt()
                }
            }
            lateral=0.92*lateral+lateralSigma*sqrt(1.0-0.92*0.92)*rng.normal()
            forward=0.95*forward+forwardSigma*sqrt(1.0-0.95*0.95)*rng.normal()
            val pos=offset+dir*s; val center=path.at(pos); val tangent=path.tangent(pos,dir)
            val wrappedPos=((pos%path.length)+path.length)%path.length
            val basisSign=if (!closed&&wrappedPos>=path.length*0.5) -1.0 else 1.0
            val bx=tangent.x*basisSign; val by=tangent.y*basisSign
            val side=lane+amplitude*sin(2.0*PI*s/wave)+lateral
            val x=center.x-side*by+forward*bx; val y=center.y+side*bx+forward*by
            val observation=XY(x+0.08*rng.normal(),y+0.08*rng.normal())
            if (history.isEmpty()) { history.add(observation); history.add(observation) }
            val filtered=XY(0.15*history[0].x+0.70*history[1].x+0.15*observation.x,
                0.15*history[0].y+0.70*history[1].y+0.15*observation.y)
            history[0]=history[1]; history[1]=observation
            if (n==next) {
                val jitter=if (n==0) firstDelay else { val scale=if (rng.unit()<0.95) 7.0 else 24.0; floor((scale*rng.normal()).coerceIn(-55.0,55.0)+0.5).toLong() }
                val p=(floor((origin.first+filtered.x/scaleX)*1e7+0.5)/1e7) to (floor((origin.second+filtered.y/scaleY)*1e7+0.5)/1e7)
                samples.add(Sample(p,startTimeMs+phase+n*1000L+jitter,reported))
                val state=classify(samples,rules); val i=samples.lastIndex; samples[i].state=state
                if (i>=2&&state==0) valid+=distance(samples[i-1].p,p)
                if (cooling==null&&valid>=stopGoal) cooling=time to v
                if (cooling?.let {time-it.first>=cool}==true && v<=0.9) break
                lastGap=if (n==0&&firstDelay>0L) 1 else if (rng.unit()<(if (lastGap==2) 0.85*skip else skip)) 2 else 1; next=n+lastGap
            }
            check(n!=49_999) { "模拟达到时间上限，无法满足有效距离" }
        }
        if (samples.size>=3&&samples[2].state!=0) { val initState=samples[2].state; samples[0].state=initState; samples[1].state=initState }
        val tracks=mutableListOf<Map<String,Any>>(); var from=0; var state=samples[1].state
        for (i in 2 until samples.size) { if (samples[i].state!=state) {
            tracks.add(track(samples.subList(from,i),state)); from=i-1; state=samples[i].state
        } }
        tracks.add(track(samples.subList(from,samples.size),state))
        val totalD=tracks.sumOf {it["distance"] as Double}; val totalT=tracks.sumOf {it["duration"] as Int}
        val pace=floor(totalT/((totalD+0.01)/1000.0)).toInt()
        tracks.add(track(samples.takeLast(1),0,true))
        val coords=samples.map {it.p}; val actual=routeDistance(coords)
        val duration=((samples.last().time-samples.first().time)/1000).toInt()
        val gaps=coords.zipWithNext {a,b->distance(a,b)}
        val payload=listOf(mapOf("fravg" to 0,"id" to rules.id,"sid" to UUID.randomUUID().toString(),
            "signpoints" to emptyList<Any>(),"spavg" to pace,"state" to "0","tracks" to tracks,"userId" to userId))
        log(LogLevel.INFO,"运动仿真 v2：${samples.size} 点，${tracks.size} 段，有效距离 ${"%.2f".format(Locale.ROOT,valid)}m")
        return RunOutcome(payload,actual,duration,samples.size,tracks.size,gaps.maxOrNull()?:0.0,
            gaps.count {it>JUMP_THRESHOLD_M},distance(coords.first(),coords.last()),
            samples.map {TrackSample(it.p.first,it.p.second,it.time)},duration/(actual/1000.0)/60.0)
    }

    /** 本地离线几何智能拟合：识别操场椭圆跑道或道路转弯圆角化并均匀补点，输入输出保持 BD09。 */
    fun smartFit(points: List<LngLat>, spacingM: Double = 6.0): List<LngLat> {
        if (points.size < 2) return points
        val spacing = spacingM.coerceIn(2.0, 20.0)
        val origin = points.first()
        val sy = 6_371_000.0 * PI / 180.0
        val sx = sy * max(cos(origin.second * PI / 180.0), 1e-6)
        val xy = points.map { XY((it.first - origin.first) * sx, (it.second - origin.second) * sy) }
        val fitted = tryFitStadiumXy(xy, spacing) ?: fitRoadCornersXy(xy, spacing)
        return fitted.map { (origin.first + it.x / sx) to (origin.second + it.y / sy) }
    }

    private fun resampleXy(pts: List<XY>, spacing: Double): List<XY> {
        if (pts.size < 2) return pts
        val out = mutableListOf(pts.first())
        var acc = 0.0
        for (i in 0 until pts.size - 1) {
            var curA = pts[i]
            val b = pts[i + 1]
            val d = curA.distance(b)
            if (d < 1e-6) continue
            var rem = d
            while (acc + rem >= spacing) {
                val need = spacing - acc
                val f = need / rem
                val next = curA.mix(b, f)
                out.add(next)
                curA = next
                rem -= need
                acc = 0.0
            }
            acc += rem
        }
        val tail = pts.last()
        if (tail.distance(out.last()) > 0.5) out.add(tail)
        return out
    }

    private fun tryFitStadiumXy(xy: List<XY>, spacing: Double): List<XY>? {
        if (xy.size < 6) return null
        val raw = xy.toMutableList()
        val closeDist = raw.first().distance(raw.last())
        if (closeDist > 35.0) return null
        if (closeDist < 2.0 && raw.size > 3) raw.removeAt(raw.lastIndex)
        val n = raw.size
        var perim = 0.0
        var area2 = 0.0
        for (i in 0 until n) {
            val a = raw[i]; val b = raw[(i + 1) % n]
            perim += a.distance(b)
            area2 += a.x * b.y - b.x * a.y
        }
        if (perim !in 240.0..620.0) return null
        val ccw = area2 >= 0.0
        val loopPts = raw + raw.first()
        val uniform = resampleXy(loopPts, 4.0).toMutableList()
        if (uniform.size > 2) uniform.removeAt(uniform.lastIndex)
        val uLen = uniform.size.toDouble()
        val mx = uniform.sumOf { it.x } / uLen
        val my = uniform.sumOf { it.y } / uLen
        var cxx = 0.0; var cxy = 0.0; var cyy = 0.0
        for (p in uniform) {
            val dx = p.x - mx; val dy = p.y - my
            cxx += dx * dx; cxy += dx * dy; cyy += dy * dy
        }
        val theta = 0.5 * atan2(2.0 * cxy, cxx - cyy)
        val ux = cos(theta); val uy = sin(theta)
        val vx = -uy; val vy = ux
        var uMin = Double.POSITIVE_INFINITY; var uMax = Double.NEGATIVE_INFINITY
        var vMin = Double.POSITIVE_INFINITY; var vMax = Double.NEGATIVE_INFINITY
        val uv = raw.map { p ->
            val dx = p.x - mx; val dy = p.y - my
            val pu = dx * ux + dy * uy; val pv = dx * vx + dy * vy
            if (pu < uMin) uMin = pu; if (pu > uMax) uMax = pu
            if (pv < vMin) vMin = pv; if (pv > vMax) vMax = pv
            XY(pu, pv)
        }
        val uCenter = (uMin + uMax) * 0.5
        val vCenter = (vMin + vMax) * 0.5
        var r = (vMax - vMin) * 0.5
        val h = max(0.0, (uMax - uMin) - (vMax - vMin)) * 0.5
        if (r !in 22.0..62.0 || h !in 12.0..85.0) return null
        fun signedDist(p: XY, radius: Double): Double {
            val lu = p.x - uCenter; val lv = p.y - vCenter
            return if (abs(lu) <= h) abs(lv) - radius else hypot(abs(lu) - h, lv) - radius
        }
        r = max(15.0, r + uv.sumOf { signedDist(it, r) } / uv.size)
        val rmse = sqrt(uv.sumOf { val e = signedDist(it, r); e * e } / uv.size)
        val stadiumPerim = 4.0 * h + 2.0 * PI * r
        if (rmse > 11.5 || abs(stadiumPerim - perim) / stadiumPerim > 0.22) return null
        val cx = mx + uCenter * ux + vCenter * vx
        val cy = my + uCenter * uy + vCenter * vy
        fun localToWorld(lu: Double, lv: Double) = XY(cx + lu * ux + lv * vx, cy + lu * uy + lv * vy)
        val arcLen = PI * r
        val seg1 = 2.0 * h; val seg2 = 2.0 * h + arcLen; val seg3 = 4.0 * h + arcLen
        fun stadiumAt(s: Double): XY {
            val w = ((s % stadiumPerim) + stadiumPerim) % stadiumPerim
            return when {
                w < seg1 -> localToWorld(-h + w, -r)
                w < seg2 -> { val a = -PI * 0.5 + (w - seg1) / r; localToWorld(h + r * cos(a), r * sin(a)) }
                w < seg3 -> localToWorld(h - (w - seg2), r)
                else -> { val a = PI * 0.5 + (w - seg3) / r; localToWorld(-h + r * cos(a), r * sin(a)) }
            }
        }
        val count = max(24, round(stadiumPerim / spacing).toInt())
        var bestS = 0.0; var bestD = Double.POSITIVE_INFINITY
        for (m in 0 until count * 2) {
            val cand = stadiumPerim * m / (count * 2)
            val d = stadiumAt(cand).distance(raw.first())
            if (d < bestD) { bestD = d; bestS = cand }
        }
        return (0..count).map { j ->
            val delta = stadiumPerim * j / count
            stadiumAt(if (ccw) bestS + delta else bestS - delta)
        }
    }

    private fun fitRoadCornersXy(xy: List<XY>, spacing: Double): List<XY> {
        val closed = xy.size >= 3 && xy.first().distance(xy.last()) <= 25.0
        val raw = xy.toMutableList()
        if (closed && raw.first().distance(raw.last()) < 1.0) raw.removeAt(raw.lastIndex)
        val n = raw.size
        val dense = mutableListOf<XY>()
        for (i in 0 until n) {
            if (!closed && (i == 0 || i == n - 1)) { dense.add(raw[i]); continue }
            val a = raw[(i + n - 1) % n]; val b = raw[i]; val c = raw[(i + 1) % n]
            val ab = a.distance(b); val bc = b.distance(c)
            if (ab < 0.5 || bc < 0.5) { dense.add(b); continue }
            val dot = (((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)) / (ab * bc)).coerceIn(-1.0, 1.0)
            val turnAngle = acos(dot)
            if (turnAngle > 10.0 * PI / 180.0 && turnAngle < 155.0 * PI / 180.0) {
                val targetR = if (turnAngle <= 45.0 * PI / 180.0) 12.0 else 8.0
                val trim = min(targetR, min(ab * 0.45, bc * 0.45))
                val pre = b.mix(a, trim / ab); val post = b.mix(c, trim / bc)
                for (k in 0..10) {
                    val f = k / 10.0; val u = 1.0 - f
                    dense.add(XY(u * u * pre.x + 2 * u * f * b.x + f * f * post.x,
                        u * u * pre.y + 2 * u * f * b.y + f * f * post.y))
                }
            } else {
                dense.add(b)
            }
        }
        if (closed && dense.isNotEmpty()) dense.add(dense.first())
        return resampleXy(dense, spacing)
    }
}
