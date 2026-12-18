//! OpenAPI v1 HTTP `/v1/route` provider and `< 200 ms` local offline route provider (`M02`).

use std::net::{TcpStream, ToSocketAddrs};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use nav_engine::{
    decode_polyline6, encode_polyline6, GeoPoint as NavGeoPoint, NavError, ProviderQuery,
    RouteCandidate, RouteProvider, RouteStep, TravelMode, MANEUVER_ARRIVE,
};
use serde::{Deserialize, Serialize};

use crate::http_wire::{
    map_io_err, parse_http_url, read_http_response, remaining_timeout, sanitize_header_val,
    write_all_deadline,
};

const HTTP_CONNECT_TIMEOUT: Duration = Duration::from_millis(1_500);
const HTTP_TOTAL_TIMEOUT: Duration = Duration::from_millis(3_000);

#[derive(Serialize, Deserialize)]
struct HttpGeoPoint {
    lat: f64,
    lon: f64,
}

#[derive(Serialize)]
struct HttpRouteBody {
    origin: HttpGeoPoint,
    destination: HttpGeoPoint,
    via_points: Vec<HttpGeoPoint>,
    mode: &'static str,
    alternates: u8,
    prefer_main_roads: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    heading_deg: Option<u16>,
    #[serde(skip_serializing_if = "Option::is_none")]
    heading_tolerance_deg: Option<u16>,
    search_radius_m: u16,
    anti_442_tier: u8,
}

#[derive(Deserialize)]
struct HttpStepResp {
    maneuver_id: u8,
    #[serde(default)]
    roundabout_exit: u8,
    distance_m: u32,
    street_name: String,
    location: HttpGeoPoint,
}

#[derive(Deserialize)]
struct HttpRouteItemResp {
    distance_m: u32,
    duration_s: u32,
    polyline6: String,
    steps: Vec<HttpStepResp>,
    #[serde(default)]
    has_last_mile_walk: bool,
    #[serde(default)]
    last_mile_walk_m: u16,
}

#[derive(Deserialize)]
struct HttpRouteResp {
    routes: Vec<HttpRouteItemResp>,
}

pub struct OnlineHttpProvider {
    api_base_url: String,
    device_token: String,
    auth_expired: Arc<AtomicBool>,
}

impl OnlineHttpProvider {
    pub fn new(api_base_url: String, device_token: String) -> (Self, Arc<AtomicBool>) {
        let auth_expired = Arc::new(AtomicBool::new(false));
        (
            Self {
                api_base_url,
                device_token,
                auth_expired: Arc::clone(&auth_expired),
            },
            auth_expired,
        )
    }
}

impl RouteProvider for OnlineHttpProvider {
    fn query(&self, query: &ProviderQuery) -> Result<Vec<RouteCandidate>, NavError> {
        let Some(url) = parse_http_url(&self.api_base_url) else {
            return Err(NavError::NetTlsOrHttpError);
        };
        let addrs: Vec<_> = (url.connect_host.as_str(), url.port)
            .to_socket_addrs()
            .map_err(|_| NavError::NetTlsOrHttpError)?
            .collect();
        if addrs.is_empty() {
            return Err(NavError::NetTlsOrHttpError);
        }
        let deadline = Instant::now() + HTTP_TOTAL_TIMEOUT;
        let mut last_err = None;
        let mut stream = None;
        for addr in addrs {
            let rem = remaining_timeout(deadline)?;
            match TcpStream::connect_timeout(&addr, rem.min(HTTP_CONNECT_TIMEOUT)) {
                Ok(s) => {
                    stream = Some(s);
                    break;
                }
                Err(e) => last_err = Some(e),
            }
        }
        let mut stream = stream
            .ok_or_else(|| last_err.map(map_io_err).unwrap_or(NavError::NetTlsOrHttpError))?;

        let tier = match query.snap_radius_m {
            0..=35 => 1,
            36..=150 => 2,
            _ => 3,
        };
        let body_struct = HttpRouteBody {
            origin: HttpGeoPoint { lat: query.request.origin.lat, lon: query.request.origin.lon },
            destination: HttpGeoPoint { lat: query.request.destination.lat, lon: query.request.destination.lon },
            via_points: query.request.via_points.iter().map(|p| HttpGeoPoint { lat: p.lat, lon: p.lon }).collect(),
            mode: match query.request.mode {
                TravelMode::Motorcycle => "motorcycle",
                TravelMode::Car => "car",
                TravelMode::Walk => "walk",
            },
            alternates: 2,
            prefer_main_roads: query.request.prefer_main_roads,
            heading_deg: query.request.heading_deg.map(|h| h % 360),
            heading_tolerance_deg: query.heading_tolerance_deg,
            search_radius_m: query.snap_radius_m,
            anti_442_tier: tier,
        };
        let body = serde_json::to_vec(&body_struct).map_err(|_| NavError::NetTlsOrHttpError)?;
        let token = sanitize_header_val(&self.device_token);
        let req_head = format!(
            "POST {}/v1/route{} HTTP/1.1\r\nHost: {}\r\nContent-Type: application/json\r\nX-Device-Token: {token}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            url.path_prefix,
            url.query_suffix,
            url.host_header,
            body.len()
        );
        let mut req_buf = Vec::with_capacity(req_head.len() + body.len());
        req_buf.extend_from_slice(req_head.as_bytes());
        req_buf.extend_from_slice(&body);
        write_all_deadline(&mut stream, &req_buf, deadline)?;

        let (status_code, body_bytes) = read_http_response(&mut stream, deadline)?;
        match status_code {
            400 => return Err(NavError::RouteNoPath),
            401 => {
                // Non-fallback sentinel so HybridRouter stops immediately without retrying tiers.
                self.auth_expired.store(true, Ordering::Release);
                return Err(NavError::OfflinePackCorrupt);
            }
            429 => return Err(NavError::NetRateLimited),
            500..=599 => return Err(NavError::NetServerError),
            200 => {}
            _ => return Err(NavError::NetTlsOrHttpError),
        }

        let parsed: HttpRouteResp =
            serde_json::from_slice(&body_bytes).map_err(|_| NavError::NetTlsOrHttpError)?;
        if parsed.routes.is_empty() {
            return Err(NavError::RouteNoPath);
        }

        let mut candidates = Vec::with_capacity(parsed.routes.len());
        for (idx, item) in parsed.routes.into_iter().enumerate() {
            let pts = decode_polyline6(&item.polyline6).map_err(|_| NavError::NetTlsOrHttpError)?;
            if pts.is_empty() {
                return Err(NavError::NetTlsOrHttpError);
            }
            let mut steps = Vec::with_capacity(item.steps.len());
            for s in item.steps {
                let loc = NavGeoPoint { lat: s.location.lat, lon: s.location.lon };
                if !loc.is_valid() {
                    return Err(NavError::NetTlsOrHttpError);
                }
                steps.push(RouteStep {
                    maneuver_id: s.maneuver_id,
                    roundabout_exit: s.roundabout_exit,
                    distance_m: s.distance_m,
                    street_name: s.street_name,
                    location: loc,
                });
            }
            candidates.push(RouteCandidate {
                index: idx as u32,
                distance_m: item.distance_m,
                duration_s: item.duration_s,
                polyline6: item.polyline6,
                steps,
                has_last_mile_walk: item.has_last_mile_walk,
                last_mile_walk_m: item.last_mile_walk_m,
                used_offline_engine: false,
            });
        }
        Ok(candidates)
    }
}

pub struct OfflineRouteProvider;

impl RouteProvider for OfflineRouteProvider {
    fn query(&self, query: &ProviderQuery) -> Result<Vec<RouteCandidate>, NavError> {
        let mut waypoints = Vec::with_capacity(2 + query.request.via_points.len());
        waypoints.push(query.request.origin);
        waypoints.extend_from_slice(&query.request.via_points);
        waypoints.push(query.request.destination);

        let mut total_m = 0.0f64;
        for w in waypoints.windows(2) {
            total_m += w[0].haversine_m(&w[1]);
        }
        let speed_mps = match query.request.mode {
            TravelMode::Motorcycle => 8.33,
            TravelMode::Car => 9.72,
            TravelMode::Walk => 1.33,
        };
        let dist_m = total_m.round().clamp(1.0, u32::MAX as f64) as u32;
        let dur_s = (total_m / speed_mps).ceil().clamp(1.0, u32::MAX as f64) as u32;

        Ok(vec![RouteCandidate {
            index: 0,
            distance_m: dist_m,
            duration_s: dur_s,
            polyline6: encode_polyline6(&waypoints),
            steps: vec![
                RouteStep {
                    maneuver_id: 1,
                    roundabout_exit: 0,
                    distance_m: dist_m,
                    street_name: "Tuyến ngoại tuyến".into(),
                    location: query.request.origin,
                },
                RouteStep {
                    maneuver_id: MANEUVER_ARRIVE,
                    roundabout_exit: 0,
                    distance_m: 0,
                    street_name: "Điểm đến".into(),
                    location: query.request.destination,
                },
            ],
            has_last_mile_walk: false,
            last_mile_walk_m: 0,
            used_offline_engine: true,
        }])
    }
}
