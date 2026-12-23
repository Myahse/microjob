import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate } from "react-router-dom";
import { api, type Job } from "../lib/api";
import { STATUS_LABEL, ZONES, currentPosition, fcfa, km, when } from "../lib/format";
import { useLoad, useRealtime, useSession } from "../lib/session";
import { Button, ErrorText } from "../components/ui";
import MapView, { COCODY, MapLayout, ServiceTile } from "../components/MapView";

type View = "client" | "worker";

/** Client/worker switch for accounts that are both. */
function ModeSwitch({ view, setView }: { view: View; setView: (v: View) => void }) {
  return (
    <div className="mb-4 inline-flex rounded-full bg-slate-100 p-1">
      {(["client", "worker"] as const).map((v) => (
        <button
          key={v}
          onClick={() => setView(v)}
          className={`rounded-full px-4 py-1.5 text-sm font-medium ${view === v ? "bg-white shadow-sm" : "text-slate-600"}`}
        >
          {v === "client" ? "🙋 Client" : "🛠 Worker"}
        </button>
      ))}
    </div>
  );
}

/** A job in progress, pinned in the panel. */
function ActiveJob({ job }: { job: Job }) {
  return (
    <Link to={`/jobs/${job.id}`} className="flex items-center gap-3 rounded-2xl bg-indigo-50 p-3 hover:bg-indigo-100">
      <span className="text-2xl">{job.category.icon}</span>
      <span className="min-w-0 flex-1">
        <span className="block truncate font-semibold">{job.title}</span>
        <span className="block text-sm text-slate-600">
          {job.worker ? `${job.worker.first_name} · ` : ""}
          {STATUS_LABEL[job.status]}
        </span>
      </span>
      <span className="text-slate-400">›</span>
    </Link>
  );
}

function ClientHome({ switcher }: { switcher: ReactNode }) {
  const { user } = useSession();
  const navigate = useNavigate();
  const cats = useLoad(() => api.categories());
  const active = useLoad(() => api.myJobs("active"));
  const [center, setCenter] = useState<[number, number]>(user?.latitude != null ? [user.latitude, user.longitude!] : COCODY);
  const [nearby, setNearby] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  useRealtime((e) => e.type === "job" && active.reload());

  const count = (lat: number, lng: number) =>
    api
      .nearbyCount(lat, lng, 3)
      .then((r) => setNearby(r.count))
      .catch(() => {});
  useEffect(() => {
    count(center[0], center[1]);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <MapLayout
      map={<MapView center={center} markers={[{ pos: center, kind: "me" }]} follow={false} onMoveEnd={count} />}
      chip={
        nearby != null && (
          <span>
            <span className={nearby > 0 ? "text-emerald-500" : "text-slate-400"}>●</span> {nearby} workers disponibles ici
          </span>
        )
      }
      panel={
        <div className="space-y-4">
          {switcher}
          <button
            onClick={() => navigate("/post")}
            className="flex w-full items-center gap-3 rounded-2xl bg-slate-100 p-4 text-left text-lg font-bold hover:bg-slate-200"
          >
            <span className="text-indigo-600">🔍</span> De quoi avez-vous besoin ?
          </button>
          <div className="grid grid-cols-3 gap-2">
            {cats.data?.map((c) => (
              <ServiceTile key={c.id} icon={c.icon} label={c.name} onClick={() => navigate(`/post?category=${c.id}`)} />
            ))}
          </div>
          <button
            className="text-sm font-medium text-indigo-700"
            onClick={() =>
              currentPosition()
                .then((p) => {
                  setCenter([p.lat, p.lng]);
                  count(p.lat, p.lng);
                })
                .catch((e) => setError(e.message))
            }
          >
            📍 Ma position
          </button>
          <ErrorText error={error ?? cats.error ?? active.error} />
          {active.data?.map((j) => (
            <ActiveJob key={j.id} job={j} />
          ))}
        </div>
      }
    />
  );
}

/** New request sliding in, with a 30-second countdown. */
function RequestCard({ job, onDone }: { job: Job; onDone: () => void }) {
  const navigate = useNavigate();
  const [left, setLeft] = useState(30);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    const t = setInterval(() => setLeft((n) => n - 1), 1000);
    return () => clearInterval(t);
  }, []);
  useEffect(() => {
    if (left <= 0) onDone();
  }, [left, onDone]);
  const accept = async () => {
    setBusy(true);
    try {
      await api.accept(job.id);
      navigate(`/jobs/${job.id}`);
    } catch (e) {
      setError((e as Error).message);
      setBusy(false);
    }
  };
  return (
    <div className="absolute inset-x-4 bottom-[50%] z-[600] rounded-3xl bg-white p-5 shadow-2xl md:bottom-6 md:left-[440px] md:right-auto md:w-[380px]">
      <div className="flex items-center justify-between">
        <span className="font-extrabold text-indigo-600">🔥 Nouveau job</span>
        <span className="flex h-8 w-8 items-center justify-center rounded-full border-2 border-indigo-600 text-xs font-bold">{left}</span>
      </div>
      <p className="mt-2 text-xl font-extrabold">
        {job.category.icon} {job.title}
      </p>
      <p className="text-sm text-slate-600">
        📍 {job.zone} {job.distance_km != null && `· 📏 ${km(job.distance_km)}`} · ⏱ {when(job.scheduled_at)}
      </p>
      <p className="mt-2 text-2xl font-black">{job.pricing_mode === "offers" ? "Proposez votre prix" : fcfa(job.budget)}</p>
      <ErrorText error={error} />
      <div className="mt-3 grid grid-cols-3 gap-2">
        <Button
          variant="secondary"
          onClick={() => {
            api.decline(job.id).catch(() => {});
            onDone();
          }}
        >
          Refuser
        </Button>
        <Button className="col-span-2" disabled={busy} onClick={job.pricing_mode === "fixed" ? accept : () => navigate(`/jobs/${job.id}`)}>
          {job.pricing_mode === "fixed" ? "Accepter" : "Voir & proposer"}
        </Button>
      </div>
    </div>
  );
}

function WorkerHome({ switcher }: { switcher: ReactNode }) {
  const { user, setUser } = useSession();
  const w = user!.worker!;
  const online = w.available;
  const feed = useLoad(() => (online && user?.latitude != null ? api.availableJobs() : Promise.resolve([] as Job[])), [online, user?.latitude]);
  const missions = useLoad(() => api.missions("active"));
  const [zone, setZone] = useState(user?.zone || ZONES[0].name);
  const [request, setRequest] = useState<Job | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const seen = useRef(new Set<string>());
  const center: [number, number] = user?.latitude != null ? [user.latitude, user.longitude!] : COCODY;

  useRealtime((e) => {
    if (e.type === "notification" && e.data.kind === "job_nearby" && e.data.job_id && !seen.current.has(e.data.job_id)) {
      seen.current.add(e.data.job_id);
      feed.reload();
      api
        .job(e.data.job_id)
        .then((j) => (j.status === "MATCHING" || j.status === "POSTED") && setRequest(j))
        .catch(() => {});
    }
    if (e.type === "job") {
      feed.reload();
      missions.reload();
    }
  });

  const setOnline = async (available: boolean, gps = false) => {
    setError(null);
    setBusy(true);
    try {
      let pos: { latitude: number; longitude: number; zone?: string } | undefined;
      if (gps) {
        const p = await currentPosition();
        pos = { latitude: p.lat, longitude: p.lng };
      } else if (user?.latitude == null || zone !== user.zone) {
        const z = ZONES.find((x) => x.name === zone)!;
        pos = { latitude: z.lat, longitude: z.lng, zone: z.name };
      }
      setUser(await api.setAvailability({ available, ...pos }));
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <MapLayout
      map={<MapView center={center} zoom={13} markers={[{ pos: center, kind: "me" }]} radiusKm={online ? w.radius_km : undefined} />}
      chip={
        <span>
          <span className={online ? "text-emerald-500" : "text-slate-400"}>●</span> {online ? "En ligne" : "Hors ligne"}
        </span>
      }
      overlay={request && <RequestCard key={request.id} job={request} onDone={() => setRequest(null)} />}
      panel={
        <div className="space-y-4">
          {switcher}
          {missions.data?.map((m) => (
            <ActiveJob key={m.id} job={m} />
          ))}
          {w.skills.length === 0 && (
            <p className="text-sm text-amber-700">
              Ajoutez vos compétences dans{" "}
              <Link to="/profile" className="underline">
                votre profil
              </Link>{" "}
              pour recevoir des jobs.
            </p>
          )}
          <div>
            <p className="text-lg font-extrabold">{online ? "Vous êtes en ligne" : "Vous êtes hors ligne"}</p>
            <p className="text-sm text-slate-500">
              {online ? `${user?.zone} · rayon ${w.radius_km} km` : "Passez en ligne pour recevoir les jobs proches."}
            </p>
          </div>
          <div className="flex gap-2">
            <select
              value={zone}
              onChange={(e) => setZone(e.target.value)}
              className="flex-1 rounded-xl border border-slate-300 bg-white px-3 py-2 text-sm"
              aria-label="Quartier"
            >
              {ZONES.map((z) => (
                <option key={z.name}>{z.name}</option>
              ))}
            </select>
            <Button variant="secondary" onClick={() => setOnline(online, true)}>
              📍 Ma position
            </Button>
          </div>
          <Button className="w-full py-3 text-base" variant={online ? "secondary" : "primary"} disabled={busy} onClick={() => setOnline(!online)}>
            {online ? "Passer hors ligne" : "Passer en ligne"}
          </Button>
          <ErrorText error={error ?? feed.error} />
          {online && (
            <div>
              <p className="mb-1 font-bold">{feed.data?.length ? `${feed.data.length} job(s) autour de vous` : "Aucun job autour de vous pour l'instant"}</p>
              <ul className="divide-y">
                {feed.data?.map((j) => (
                  <li key={j.id}>
                    <Link to={`/jobs/${j.id}`} className="flex items-center gap-3 py-2 hover:bg-slate-50">
                      <span className="text-xl">{j.category.icon}</span>
                      <span className="min-w-0 flex-1">
                        <span className="block truncate font-medium">{j.title}</span>
                        <span className="text-xs text-slate-500">
                          {km(j.distance_km)} · {when(j.scheduled_at)}
                        </span>
                      </span>
                      <span className="font-bold">{j.pricing_mode === "offers" ? "Proposez votre prix" : fcfa(j.budget)}</span>
                    </Link>
                  </li>
                ))}
              </ul>
            </div>
          )}
        </div>
      }
    />
  );
}

export default function Home() {
  const { user } = useSession();
  const [view, setViewState] = useState<View>(() => {
    try {
      const saved = localStorage.getItem("microjob.view");
      if (saved === "client" || saved === "worker") return saved;
    } catch {
      /* storage unavailable */
    }
    return user?.is_worker && !user.is_client ? "worker" : "client";
  });
  const setView = (v: View) => {
    setViewState(v);
    try {
      localStorage.setItem("microjob.view", v);
    } catch {
      /* storage unavailable */
    }
  };
  if (!user) return null;
  const switcher = user.is_worker && user.is_client ? <ModeSwitch view={view} setView={setView} /> : null;
  return (view === "worker" || !user.is_client) && user.is_worker && user.worker ? (
    <WorkerHome switcher={switcher} />
  ) : (
    <ClientHome switcher={switcher} />
  );
}
