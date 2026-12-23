import { useEffect, type ReactNode } from "react";
import L from "leaflet";
import "leaflet/dist/leaflet.css";
import { Circle, MapContainer, Marker, TileLayer, useMap, useMapEvents } from "react-leaflet";

/** OpenStreetMap tiles need no key but are for light use: set VITE_MAP_TILES to a Mapbox/MapTiler URL for launch. */
const TILES: string = import.meta.env.VITE_MAP_TILES || "https://tile.openstreetmap.org/{z}/{x}/{y}.png";

export const COCODY: [number, number] = [5.355, -3.98];

/** The theme's primary colour, read from Tailwind's variable (SVG attributes cannot take var()). */
const brand = () => getComputedStyle(document.documentElement).getPropertyValue("--color-indigo-600").trim() || "currentColor";

export type MapMarker = { pos: [number, number]; kind: "me" | "job" | "worker" | "searching" };

// Markers are plain HTML so no image assets are needed.
const icons = {
  me: L.divIcon({ className: "", html: '<div class="mj-me"></div>', iconSize: [22, 22], iconAnchor: [11, 11] }),
  job: L.divIcon({ className: "", html: '<div class="mj-pin"></div>', iconSize: [34, 44], iconAnchor: [17, 44] }),
  worker: L.divIcon({ className: "", html: '<div class="mj-worker">🛠</div>', iconSize: [40, 40], iconAnchor: [20, 20] }),
  searching: L.divIcon({
    className: "",
    html: '<div class="mj-pulse"><span></span><span></span><i></i></div>',
    iconSize: [160, 160],
    iconAnchor: [80, 80],
  }),
};

function Follow({ center, zoom }: { center: [number, number]; zoom: number }) {
  const map = useMap();
  useEffect(() => {
    map.setView(center, map.getZoom() || zoom);
  }, [map, center[0], center[1]]); // eslint-disable-line react-hooks/exhaustive-deps
  return null;
}

/** Keeps every point in view, clear of the panel (left on desktop, bottom on phones). */
function Fit({ points }: { points: [number, number][] }) {
  const map = useMap();
  const key = points.map((p) => p.join(",")).join(";");
  useEffect(() => {
    if (points.length < 2) return;
    const wide = window.innerWidth >= 768;
    map.fitBounds(L.latLngBounds(points), {
      paddingTopLeft: wide ? [440, 80] : [40, 80],
      paddingBottomRight: wide ? [60, 60] : [40, Math.round(window.innerHeight * 0.5)],
      maxZoom: 16,
    });
  }, [map, key]); // eslint-disable-line react-hooks/exhaustive-deps
  return null;
}

function Moves({ onMoveEnd }: { onMoveEnd: (lat: number, lng: number) => void }) {
  useMapEvents({
    moveend: (e) => {
      const c = e.target.getCenter();
      onMoveEnd(c.lat, c.lng);
    },
  });
  return null;
}

/** Full-bleed map behind the panels. */
export default function MapView({
  center,
  zoom = 14,
  markers = [],
  radiusKm,
  onMoveEnd,
  follow = true,
  fit,
}: {
  center: [number, number];
  zoom?: number;
  markers?: MapMarker[];
  radiusKm?: number;
  onMoveEnd?: (lat: number, lng: number) => void;
  follow?: boolean;
  /** Points to keep in view together (overrides follow). */
  fit?: [number, number][];
}) {
  return (
    <MapContainer center={center} zoom={zoom} zoomControl={false} className="h-full w-full" attributionControl>
      <TileLayer url={TILES} attribution="© OpenStreetMap" />
      {fit && fit.length > 1 ? <Fit points={fit} /> : follow && <Follow center={center} zoom={zoom} />}
      {onMoveEnd && <Moves onMoveEnd={onMoveEnd} />}
      {radiusKm && <Circle center={center} radius={radiusKm * 1000} pathOptions={{ color: brand(), weight: 1.5, fillOpacity: 0.06 }} />}
      {markers.map((m, i) => (
        <Marker key={`${m.kind}-${i}`} position={m.pos} icon={icons[m.kind]} interactive={false} />
      ))}
    </MapContainer>
  );
}

/**
 * Map-first page: the map fills the space under the header, a chip floats
 * at the top and the panel floats on the left (a bottom sheet on phones).
 */
export function MapLayout({ map, chip, panel, overlay }: { map: ReactNode; chip?: ReactNode; panel: ReactNode; overlay?: ReactNode }) {
  return (
    <div className="fixed inset-x-0 bottom-0" style={{ top: "var(--header-h, 57px)" }}>
      <div className="absolute inset-0 z-0">{map}</div>
      {overlay}
      {chip && (
        <div className="pointer-events-none absolute inset-x-0 top-4 z-[500] flex justify-center md:left-[440px]">
          <div className="pointer-events-auto rounded-full bg-white px-4 py-2 text-sm font-semibold shadow-lg">{chip}</div>
        </div>
      )}
      <div className="absolute inset-x-0 bottom-0 z-[500] max-h-[48%] overflow-y-auto rounded-t-3xl bg-white p-4 shadow-2xl md:bottom-auto md:left-4 md:right-auto md:top-4 md:max-h-[calc(100%-2rem)] md:w-[400px] md:rounded-3xl md:p-5">
        <div className="mx-auto mb-3 h-1 w-10 rounded-full bg-slate-300 md:hidden" />
        {panel}
      </div>
    </div>
  );
}

/** Round action with a caption: Appeler, Message, Annuler… */
export function RoundAction({
  icon,
  label,
  onClick,
  href,
  danger,
  disabled,
}: {
  icon: string;
  label: string;
  onClick?: () => void;
  href?: string;
  danger?: boolean;
  disabled?: boolean;
}) {
  const cls = `flex h-14 w-14 items-center justify-center rounded-full text-xl transition ${
    danger ? "bg-rose-100 text-rose-700 hover:bg-rose-200" : "bg-indigo-50 text-indigo-700 hover:bg-indigo-100"
  } ${disabled ? "pointer-events-none opacity-40" : ""}`;
  return (
    <div className="flex flex-col items-center gap-1 text-xs font-medium text-slate-700">
      {href ? (
        <a href={href} className={cls} aria-label={label}>
          {icon}
        </a>
      ) : (
        <button type="button" onClick={onClick} className={cls} aria-label={label} disabled={disabled}>
          {icon}
        </button>
      )}
      {label}
    </div>
  );
}

/** Service tile (💻 Tech, 🎨 Design…). */
export function ServiceTile({ icon, label, selected, onClick }: { icon: string; label: string; selected?: boolean; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={`flex h-20 flex-col items-center justify-center rounded-2xl text-sm font-semibold transition ${
        selected ? "bg-indigo-50 ring-2 ring-indigo-600" : "bg-slate-100 hover:bg-slate-200"
      }`}
    >
      <span className="text-2xl">{icon}</span>
      {label}
    </button>
  );
}
