import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { GpsPoint } from '../model/RouteInfo';

/**
 * GPS 工具
 * 迁移自 Android: com.sjtu.runner.utils.GpsUtil
 */
export class GpsUtil {
  static readonly EARTH_RADIUS: number = 6371000.0;
  private static readonly X_PI: number = Math.PI * 3000.0 / 180.0;
  private static readonly KRASOVSKY_A: number = 6378245.0;
  private static readonly KRASOVSKY_EE: number = 0.00669342162296594323;

  /** 半正矢球面距离（米），参数顺序与 Android 版保持一致 */
  static haversineDistance(lat1: number, lon1: number, lat2: number, lon2: number): number {
    const dLat = (lat2 - lat1) * Math.PI / 180.0;
    const dLon = (lon2 - lon1) * Math.PI / 180.0;
    const a = Math.pow(Math.sin(dLat / 2), 2) +
      Math.cos(lat1 * Math.PI / 180.0) * Math.cos(lat2 * Math.PI / 180.0) *
      Math.pow(Math.sin(dLon / 2), 2);
    const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
    return GpsUtil.EARTH_RADIUS * c;
  }

  private static outOfChina(lon: number, lat: number): boolean {
    return !(lon >= 72.004 && lon <= 137.8347 && lat >= 0.8293 && lat <= 55.8271);
  }

  private static transformLat(x: number, y: number): number {
    let r = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * Math.sqrt(Math.abs(x));
    r += (20.0 * Math.sin(6.0 * x * Math.PI) + 20.0 * Math.sin(2.0 * x * Math.PI)) * 2.0 / 3.0;
    r += (20.0 * Math.sin(y * Math.PI) + 40.0 * Math.sin(y / 3.0 * Math.PI)) * 2.0 / 3.0;
    r += (160.0 * Math.sin(y / 12.0 * Math.PI) + 320.0 * Math.sin(y * Math.PI / 30.0)) * 2.0 / 3.0;
    return r;
  }

  private static transformLon(x: number, y: number): number {
    let r = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * Math.sqrt(Math.abs(x));
    r += (20.0 * Math.sin(6.0 * x * Math.PI) + 20.0 * Math.sin(2.0 * x * Math.PI)) * 2.0 / 3.0;
    r += (20.0 * Math.sin(x * Math.PI) + 40.0 * Math.sin(x / 3.0 * Math.PI)) * 2.0 / 3.0;
    r += (150.0 * Math.sin(x / 12.0 * Math.PI) + 300.0 * Math.sin(x / 30.0 * Math.PI)) * 2.0 / 3.0;
    return r;
  }

  /** 将系统定位返回的 WGS84 坐标转为国内地图与交大打卡接口使用的 GCJ02 坐标 */
  static wgs84ToGcj02(lon: number, lat: number): GpsPoint {
    if (GpsUtil.outOfChina(lon, lat)) {
      return new GpsPoint(lon, lat);
    }
    let dLat = GpsUtil.transformLat(lon - 105.0, lat - 35.0);
    let dLon = GpsUtil.transformLon(lon - 105.0, lat - 35.0);
    const radLat = lat / 180.0 * Math.PI;
    const magic = 1.0 - GpsUtil.KRASOVSKY_EE * Math.pow(Math.sin(radLat), 2);
    const sqrtMagic = Math.sqrt(magic);
    dLat = (dLat * 180.0) / ((GpsUtil.KRASOVSKY_A * (1.0 - GpsUtil.KRASOVSKY_EE)) / (magic * sqrtMagic) * Math.PI);
    dLon = (dLon * 180.0) / (GpsUtil.KRASOVSKY_A / sqrtMagic * Math.cos(radLat) * Math.PI);
    return new GpsPoint(lon + dLon, lat + dLat);
  }

  /** 将 GCJ02 坐标转为项目路线文件使用的 BD09 坐标（与 DataGenerator.correct 互逆） */
  static gcj02ToBd09(lon: number, lat: number): GpsPoint {
    const z = Math.hypot(lon, lat) + 0.00002 * Math.sin(lat * GpsUtil.X_PI);
    const theta = Math.atan2(lat, lon) + 0.000003 * Math.cos(lon * GpsUtil.X_PI);
    return new GpsPoint(z * Math.cos(theta) + 0.0065, z * Math.sin(theta) + 0.006);
  }

  /** 解析 "lon,lat" 文本为坐标列表 */
  static parseCoordinates(text: string): GpsPoint[] {
    const list: GpsPoint[] = [];
    const lines = text.split(/\r?\n/);
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim();
      if (line.length === 0) {
        continue;
      }
      const parts = line.split(',');
      if (parts.length === 2) {
        const lon = parseFloat(parts[0]);
        const lat = parseFloat(parts[1]);
        if (!isNaN(lon) && !isNaN(lat)) {
          list.push(new GpsPoint(lon, lat));
        }
      }
    }
    return list;
  }

  /** 统计路线文本行数（用于显示点数） */
  static countCoordinateLines(text: string): number {
    let count = 0;
    const lines = text.split(/\r?\n/);
    for (let i = 0; i < lines.length; i++) {
      if (lines[i].trim().length > 0) {
        count++;
      }
    }
    return count;
  }

  static readRawRouteTextSync(context: common.Context, fileName: string): string {
    try {
      const content: Uint8Array = context.resourceManager.getRawFileContentSync(fileName);
      const decoder = util.TextDecoder.create('utf-8');
      return decoder.decodeToString(content);
    } catch (e) {
      return '';
    }
  }

  static readDefaultRouteTextSync(context: common.Context): string {
    return GpsUtil.readRawRouteTextSync(context, 'route_coordinates.txt');
  }

  static async readRawCoordinates(context: common.Context, fileName: string): Promise<GpsPoint[]> {
    const text = GpsUtil.readRawRouteTextSync(context, fileName);
    return GpsUtil.parseCoordinates(text);
  }

  static async readDefaultCoordinates(context: common.Context): Promise<GpsPoint[]> {
    return GpsUtil.readRawCoordinates(context, 'route_coordinates.txt');
  }

  /** 从沙箱文件读取坐标，等价 Android GpsUtil.readCoordinatesFromFile(file) */
  static readCoordinatesFromFile(filePath: string): GpsPoint[] {
    try {
      if (!fs.accessSync(filePath)) {
        return [];
      }
      const text = fs.readTextSync(filePath, { encoding: 'utf-8' });
      return GpsUtil.parseCoordinates(text);
    } catch (e) {
      return [];
    }
  }
}
