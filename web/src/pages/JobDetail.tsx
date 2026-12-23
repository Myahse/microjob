import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useLocation, useParams } from "react-router-dom";
import { api, mediaUrl, type Application, type Job, type JobStatus, type PersonRef } from "../lib/api";
import { REPORT_TYPES, STATUS_LABEL, ZONES, ago, etaMinutes, fcfa, km, when } from "../lib/format";
import { useLoad, useRealtime, useSession } from "../lib/session";
import Chat from "../components/Chat";
import { Avatar, Button, ErrorText, Input, Select, Stars, Textarea } from "../components/ui";
import MapView, { COCODY, MapLayout, RoundAction, type MapMarker } from "../components/MapView";

const OPEN: JobStatus[] = ["POSTED", "MATCHING"];
const ACTIVE: JobStatus[] = ["ASSIGNED", "WORKER_ON_THE_WAY", "ARRIVED", "STARTED", "AWAITING_CONFIRMATION"];
const FINISHED: JobStatus[] = ["COMPLETED", "PAID", "RATED"];
const CANCELLABLE: JobStatus[] = ["ASSIGNED", "WORKER_ON_THE_WAY", "ARRIVED"];
const PAY_LABEL: Record<string, string> = { held: "🔒 Retenu", released: "✅ Versé", refunded: "↩️ Remboursé", partially_refunded: "↩️ Partiel" };

function Headline({ title, subtitle }: { title: string; subtitle?: string }) {
  return (
    <div>
      <h1 className="text-xl font-extrabold">{title}</h1>
      {subtitle && <p className="text-sm text-slate-500">{subtitle}</p>}
    </div>
  );
}

function Person({ p, note }: { p: PersonRef; note?: string }) {
  return (
    <Link to={`/users/${p.id}`} className="flex items-center gap-3 rounded-2xl hover:bg-slate-50">
      <Avatar url={p.avatar_url} name={p.first_name} size={52} />
      <span>
        <span className="block font-bold">
          {p.first_name} {p.last_name}
        </span>
        <span className="text-sm">
          <Stars value={p.rating} count={p.rating_count} />
          {note && <span className="text-slate-500"> · {note}</span>}
        </span>
      </span>
    </Link>
  );
}

/** Place, time, price and payment state in one block. */
function Summary({ job }: { job: Job }) {
  const price = job.pricing_mode === "offers" && !job.agreed_price ? "Proposez votre prix" : fcfa(job.agreed_price ?? job.budget);
  return (
    <div className="space-y-1.5 rounded-2xl bg-slate-100 p-3 text-sm">
      <p className="flex justify-between gap-2">
        <span>📍 {job.address ? `${job.address} · ${job.zone}` : job.zone}</span>
        {job.distance_km != null && <span className="font-semibold">{km(job.distance_km)}</span>}
      </p>
      <p>
        🕕 {when(job.scheduled_at)} · {job.duration_minutes} min
      </p>
      <p className="flex justify-between">
        <span>💳 {job.payment ? PAY_LABEL[job.payment.status] : "Prix"}</span>
        <span className="font-bold">{price}</span>
      </p>
      {job.payment && (
        <p className="text-xs text-slate-500">
          Commission {Math.round(job.payment.commission_rate * 100)} % · le worker reçoit {fcfa(job.payment.worker_amount)}
          {job.payment.refunded_amount > 0 && ` · remboursé ${fcfa(job.payment.refunded_amount)}`}
        </p>
      )}
    </div>
  );
}

function Offers({ job, onChosen }: { job: Job; onChosen: (j: Job) => void }) {
  const apps = useLoad(() => api.applications(job.id), [job.id, job.applications_count]);
  const [error, setError] = useState<string | null>(null);
  const choose = async (a: Application) => {
    try {
      onChosen(await api.choose(job.id, a.id));
    } catch (e) {
      setError((e as Error).message);
    }
  };
  const pending = apps.data?.filter((a) => a.status === "pending") ?? [];
  return (
    <div className="space-y-2">
      <ErrorText error={error ?? apps.error} />
      {pending.length === 0 && <div className="h-1 overflow-hidden rounded bg-indigo-100"><div className="h-1 w-1/3 animate-pulse bg-indigo-600" /></div>}
      {pending.map((a) => (
        <div key={a.id} className="flex items-center gap-3 rounded-2xl border border-slate-200 p-3">
          <Avatar url={a.worker?.avatar_url} name={a.worker?.first_name ?? "?"} />
          <div className="min-w-0 flex-1">
            <p className="font-semibold">
              {a.worker?.first_name} {a.worker?.last_name}
            </p>
            <p className="text-xs text-slate-500">
              <Stars value={a.worker?.rating ?? 0} count={a.worker?.rating_count} /> · {a.worker?.completed_jobs} jobs réalisés
              {a.distance_km != null && ` · ${km(a.distance_km)}`}
            </p>
            {a.message && <p className="truncate text-sm">« {a.message} »</p>}
          </div>
          <div className="text-right">
            <p className="font-extrabold">{fcfa(a.price)}</p>
            <Button className="mt-1 px-3 py-1" onClick={() => choose(a)}>
              Accepter
            </Button>
          </div>
        </div>
      ))}
    </div>
  );
}

/** Big stars and quick tags, as at the end of a ride. */
function Rating({ job, onDone }: { job: Job; onDone: (j: Job) => void }) {
  const isClient = job.my_role === "client";
  const other = isClient ? job.worker! : job.client;
  const tags: Record<string, string> = isClient
    ? { Ponctuel: "punctuality", "Bonne communication": "communication", "Travail soigné": "quality" }
    : { Respectueux: "respect", "Bonne communication": "communication", "Paiement sans souci": "payment" };
  const [rating, setRating] = useState(5);
  const [picked, setPicked] = useState<string[]>([]);
  const [comment, setComment] = useState("");
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    try {
      onDone(await api.review(job.id, { rating, comment, ...Object.fromEntries(picked.map((t) => [tags[t], 5])) }));
    } catch (e) {
      setError((e as Error).message);
    }
  };
  return (
    <div className="space-y-3 text-center">
      <div className="flex justify-center">
        <Avatar url={other.avatar_url} name={other.first_name} size={64} />
      </div>
      <h2 className="text-xl font-extrabold">Comment s'est passé le job avec {other.first_name} ?</h2>
      <div className="flex justify-center gap-1" role="radiogroup" aria-label="Note">
        {[1, 2, 3, 4, 5].map((n) => (
          <button key={n} type="button" role="radio" aria-checked={rating === n} aria-label={`${n} étoiles`} onClick={() => setRating(n)} className={`text-4xl ${n <= rating ? "" : "opacity-25"}`}>
            ⭐
          </button>
        ))}
      </div>
      <div className="flex flex-wrap justify-center gap-2">
        {Object.keys(tags).map((t) => (
          <button
            key={t}
            type="button"
            aria-pressed={picked.includes(t)}
            onClick={() => setPicked(picked.includes(t) ? picked.filter((x) => x !== t) : [...picked, t])}
            className={`rounded-full border px-3 py-1.5 text-sm ${picked.includes(t) ? "border-indigo-600 bg-indigo-50 text-indigo-700" : "border-slate-300"}`}
          >
            {t}
          </button>
        ))}
      </div>
      <Input aria-label="Commentaire" placeholder="Un commentaire ? (optionnel)" value={comment} onChange={(e) => setComment(e.target.value)} />
      <ErrorText error={error} />
      <Button className="w-full py-3 text-base" onClick={submit}>
        Envoyer
      </Button>
    </div>
  );
}

/** Shares the worker's live position with the client while travelling: once at once, then every 15 s on the move. */
function useLocationSharing(jobId: string, active: boolean) {
  const last = useRef(0);
  useEffect(() => {
    if (!active || !navigator.geolocation) return;
    const send = (p: GeolocationPosition) => {
      last.current = Date.now();
      api.shareLocation(jobId, p.coords.latitude, p.coords.longitude).catch(() => {});
    };
    navigator.geolocation.getCurrentPosition(send, () => {}, { enableHighAccuracy: true });
    const id = navigator.geolocation.watchPosition((p) => Date.now() - last.current >= 15000 && send(p), () => {}, { enableHighAccuracy: true });
    return () => navigator.geolocation.clearWatch(id);
  }, [jobId, active]);
}

export default function JobDetail() {
  const { id = "" } = useParams();
  const { user } = useSession();
  const notified = (useLocation().state as { notified?: number } | null)?.notified;
  const job = useLoad(() => api.job(id), [id]);
  const [error, setError] = useState<string | null>(null);
  const [offer, setOffer] = useState("");
  const [showChat, setShowChat] = useState(false);
  const [showReport, setShowReport] = useState(false);
  const [reportType, setReportType] = useState("not_done");
  const [reportText, setReportText] = useState("");
  useRealtime((e) => e.type === "job" && e.data.job_id === id && job.reload(), [id]);
  const j = job.data;
  const travelling = !!j && j.my_role === "worker" && (j.status === "ASSIGNED" || j.status === "WORKER_ON_THE_WAY");
  useLocationSharing(id, travelling);

  if (job.error) return <ErrorText error={job.error} />;
  if (!j) return <p className="text-slate-500">Chargement…</p>;

  const run = async (fn: () => Promise<Job | void>) => {
    setError(null);
    try {
      const res = await fn();
      if (res) job.setData(res);
      else job.reload();
    } catch (e) {
      setError((e as Error).message);
    }
  };
  const cancel = () => {
    const reason = prompt("Pourquoi annulez-vous ?");
    if (reason) run(() => api.cancel(j.id, reason));
  };

  const zone = ZONES.find((z) => z.name === j.zone);
  const place: [number, number] = j.latitude != null ? [j.latitude, j.longitude!] : zone ? [zone.lat, zone.lng] : COCODY;
  const a = j.assignment;
  const workerAt: [number, number] | null = a?.worker_latitude != null && CANCELLABLE.includes(j.status) ? [a.worker_latitude, a.worker_longitude!] : null;
  const isOpen = OPEN.includes(j.status);
  const markers: MapMarker[] = [{ pos: place, kind: j.my_role === "client" && isOpen ? "searching" : "job" }];
  if (workerAt) markers.push({ pos: workerAt, kind: "worker" });
  if (j.my_role === "candidate" && user?.latitude != null) markers.push({ pos: [user.latitude, user.longitude!], kind: "me" });
  const mine = j.my_role === "client" || j.my_role === "worker";
  const canReport = mine && (ACTIVE.includes(j.status) || FINISHED.includes(j.status)) && !j.open_report;
  const callHref = j.contact_phone ? `tel:${j.contact_phone}` : undefined;

  const actions = (third: ReactNode) => (
    <div className="flex justify-around">
      <RoundAction icon="📞" label="Appeler" href={callHref} disabled={!callHref} />
      <RoundAction icon="💬" label="Message" onClick={() => setShowChat(!showChat)} disabled={!j.has_conversation} />
      {third}
    </div>
  );

  let body: ReactNode;
  if (j.status === "CANCELLED") {
    body = <Headline title="❌ Job annulé" subtitle={j.title} />;
  } else if (j.status === "DISPUTED") {
    body = <Headline title="⚖️ Litige en cours" subtitle="L'équipe MicroJob examine la situation. Le paiement reste bloqué." />;
  } else if (j.my_role === "candidate") {
    body = isOpen ? (
      <div className="space-y-3">
        <Headline title={j.title} subtitle={`${j.category.icon} ${j.category.name}${j.skill_name ? ` · ${j.skill_name}` : ""}`} />
        {j.description && <p className="text-slate-700">{j.description}</p>}
        {j.pricing_mode === "fixed" ? (
          <Button className="w-full py-3 text-base" onClick={() => run(() => api.accept(j.id))}>
            Accepter · {fcfa(j.budget)}
          </Button>
        ) : (
          <div className="flex gap-2">
            <Input aria-label="Votre prix (FCFA)" type="number" min={0} step={500} placeholder="Votre prix (FCFA)" value={offer} onChange={(e) => setOffer(e.target.value)} />
            <Button disabled={!offer} onClick={() => run(() => api.apply(j.id, Number(offer), ""))}>
              {j.my_application?.status === "pending" ? "Modifier" : "Proposer"}
            </Button>
          </div>
        )}
        {j.my_application?.status === "pending" && <p className="text-sm text-indigo-700">Offre envoyée : {fcfa(j.my_application.price)}</p>}
        <Button variant="secondary" className="w-full" onClick={() => run(() => api.decline(j.id))}>
          Refuser
        </Button>
      </div>
    ) : (
      <Headline title="Job attribué" subtitle="Un autre worker a pris ce job." />
    );
  } else if (j.my_role === "client" && isOpen) {
    body = (
      <div className="space-y-3">
        {j.pricing_mode === "offers" ? (
          <>
            <Headline title={j.applications_count ? `Offres reçues (${j.applications_count})` : "En attente d'offres…"} subtitle="Les workers proches proposent leur prix. Choisissez." />
            <Offers job={j} onChosen={(x) => job.setData(x)} />
          </>
        ) : (
          <>
            <Headline
              title="Recherche d'un worker…"
              subtitle={notified != null ? `${notified} worker(s) compatible(s) notifié(s).` : "Les workers proches reçoivent votre demande."}
            />
            <div className="h-1 overflow-hidden rounded bg-indigo-100">
              <div className="h-1 w-1/3 animate-pulse bg-indigo-600" />
            </div>
          </>
        )}
        <Button variant="secondary" className="w-full" onClick={cancel}>
          Annuler la demande
        </Button>
      </div>
    );
  } else if (FINISHED.includes(j.status) && mine && !j.reviewed_by_me) {
    body = <Rating job={j} onDone={(x) => job.setData(x)} />;
  } else if (FINISHED.includes(j.status)) {
    body = (
      <Headline
        title="✅ Job terminé"
        subtitle={j.my_role === "worker" ? `+${fcfa(j.payment?.worker_amount ?? j.agreed_price ?? j.budget)} sur votre solde` : `Merci ! Paiement de ${fcfa(j.agreed_price ?? j.budget)} effectué.`}
      />
    );
  } else if (j.my_role === "client") {
    const w = j.worker!;
    const dist = a?.worker_distance_km;
    const title =
      j.status === "ASSIGNED"
        ? `${w.first_name} a accepté votre job`
        : j.status === "WORKER_ON_THE_WAY"
          ? dist != null
            ? `${w.first_name} arrive · ~${etaMinutes(dist)} min`
            : `${w.first_name} est en route`
          : j.status === "ARRIVED"
            ? `${w.first_name} est arrivé`
            : j.status === "STARTED"
              ? "Job en cours"
              : "Le job est terminé ?";
    body = (
      <div className="space-y-4">
        <Headline title={title} subtitle={dist != null && j.status === "WORKER_ON_THE_WAY" ? `À ${km(dist)} de chez vous` : j.title} />
        {j.status === "AWAITING_CONFIRMATION" && (
          <>
            <p className="text-sm">
              {w.first_name} indique avoir terminé. Confirmez pour lui verser {fcfa(j.payment?.worker_amount ?? j.agreed_price ?? j.budget)}.
            </p>
            <Button className="w-full py-3 text-base" onClick={() => run(() => api.confirm(j.id))}>
              Confirmer la fin du job
            </Button>
          </>
        )}
        <Person p={w} note={`${w.completed_jobs ?? 0} jobs réalisés`} />
        {actions(
          CANCELLABLE.includes(j.status) ? (
            <RoundAction icon="✕" label="Annuler" danger onClick={cancel} />
          ) : (
            <RoundAction icon="⚑" label="Signaler" danger onClick={() => setShowReport(true)} disabled={!canReport} />
          ),
        )}
      </div>
    );
  } else {
    // Assigned worker: one big button for the next step.
    const next: Record<string, [string, JobStatus] | undefined> = {
      ASSIGNED: ["Je pars", "WORKER_ON_THE_WAY"],
      WORKER_ON_THE_WAY: ["Je suis arrivé", "ARRIVED"],
      ARRIVED: ["Commencer le job", "STARTED"],
      STARTED: ["Job terminé", "AWAITING_CONFIRMATION"],
    };
    const step = next[j.status];
    body = (
      <div className="space-y-4">
        <Headline title={j.title} subtitle={`${j.address || j.zone} · ${fcfa(j.agreed_price ?? j.budget)}`} />
        <Person p={j.client} note="Client" />
        {actions(
          <RoundAction
            icon="🧭"
            label="Itinéraire"
            href={j.latitude != null ? `https://www.google.com/maps/dir/?api=1&destination=${j.latitude},${j.longitude}` : undefined}
            disabled={j.latitude == null}
          />,
        )}
        {step ? (
          <Button className="w-full py-3 text-base" onClick={() => run(() => api.advance(j.id, step[1]))}>
            {step[0]}
          </Button>
        ) : (
          <p className="text-center text-sm text-slate-600">En attente de confirmation du client…</p>
        )}
        {j.status === "ASSIGNED" && (
          <button className="w-full text-sm text-indigo-700" onClick={() => run(() => api.advance(j.id, "STARTED"))}>
            Commencer directement (job à distance)
          </button>
        )}
        {travelling && <p className="text-center text-xs text-slate-500">📍 Votre position est partagée avec le client</p>}
      </div>
    );
  }

  return (
    <MapLayout
      map={<MapView center={place} zoom={15} markers={markers} fit={workerAt ? [place, workerAt] : undefined} />}
      chip={STATUS_LABEL[j.status]}
      panel={
        <div className="space-y-4">
          <ErrorText error={error} />
          {body}
          <Summary job={j} />
          {j.photos.length > 0 && (
            <div className="flex flex-wrap gap-2">
              {j.photos.map((p) => (
                <a key={p} href={mediaUrl(p)} target="_blank" rel="noreferrer">
                  <img src={mediaUrl(p)} className="h-16 w-16 rounded-lg object-cover" alt="" />
                </a>
              ))}
            </div>
          )}
          {showChat && j.has_conversation && <Chat jobId={j.id} closed={j.status === "CANCELLED"} />}
          {showReport && (
            <div className="space-y-2 rounded-2xl border border-slate-200 p-3">
              <h3 className="font-bold">Signaler un problème</h3>
              <Select aria-label="Type de problème" value={reportType} onChange={(e) => setReportType(e.target.value)}>
                {Object.entries(REPORT_TYPES).map(([k, v]) => (
                  <option key={k} value={k}>
                    {v}
                  </option>
                ))}
              </Select>
              <Textarea aria-label="Description" rows={3} placeholder="Décrivez le problème" value={reportText} onChange={(e) => setReportText(e.target.value)} />
              <Button
                variant="danger"
                onClick={() =>
                  run(async () => {
                    const res = await api.report(j.id, reportType, reportText);
                    setShowReport(false);
                    return res;
                  })
                }
              >
                Envoyer le signalement
              </Button>
            </div>
          )}
          {j.open_report && <p className="text-sm text-rose-700">⚖️ Un signalement est en cours d'examen.</p>}
          <div className="flex flex-wrap gap-3 text-sm">
            {/* The client cancels from the round action or the search panel. */}
            {j.my_role === "worker" && CANCELLABLE.includes(j.status) && (
              <button className="text-slate-600 underline" onClick={cancel}>
                Annuler le job
              </button>
            )}
            {canReport && !showReport && !(j.my_role === "client" && ACTIVE.includes(j.status) && !CANCELLABLE.includes(j.status)) && (
              <button className="text-slate-600 underline" onClick={() => setShowReport(true)}>
                ⚠️ Signaler un problème
              </button>
            )}
          </div>
          {j.history && j.history.length > 0 && (
            <details className="text-sm">
              <summary className="cursor-pointer font-semibold">Historique</summary>
              <ul className="mt-2 space-y-1">
                {j.history.map((h, i) => (
                  <li key={i} className="flex justify-between gap-2">
                    <span>
                      {STATUS_LABEL[h.status as JobStatus] ?? h.status}
                      {h.note && <span className="text-slate-500"> — {h.note}</span>}
                    </span>
                    <span className="shrink-0 text-xs text-slate-400">{ago(h.created_at)}</span>
                  </li>
                ))}
              </ul>
            </details>
          )}
        </div>
      }
    />
  );
}
