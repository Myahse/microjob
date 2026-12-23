import { useState, type FormEvent } from "react";
import { useNavigate, useSearchParams } from "react-router-dom";
import { api, mediaUrl } from "../lib/api";
import { ZONES, currentPosition, fcfa, nearestZone } from "../lib/format";
import { useLoad, useSession } from "../lib/session";
import { Button, ErrorText, Field, Input, Textarea } from "../components/ui";
import MapView, { MapLayout, ServiceTile } from "../components/MapView";

const chip = (on: boolean) =>
  `rounded-full border px-3 py-1.5 text-sm font-medium ${on ? "border-indigo-600 bg-indigo-50 text-indigo-700" : "border-slate-300 hover:bg-slate-50"}`;

/** Ordering a job like a ride: move the map under the pin, fill the panel, Commander. */
export default function PostJob() {
  const { user } = useSession();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const cats = useLoad(() => api.categories());
  const home = ZONES.find((z) => z.name === user?.zone) ?? ZONES[0];
  const [center, setCenter] = useState<[number, number]>(user?.latitude != null ? [user.latitude, user.longitude!] : [home.lat, home.lng]);
  const [place, setPlace] = useState<[number, number]>(center);
  const [categoryId, setCategoryId] = useState(Number(params.get("category")) || 0);
  const [skillId, setSkillId] = useState(0);
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [address, setAddress] = useState("");
  const [later, setLater] = useState(false);
  const [date, setDate] = useState("");
  const [time, setTime] = useState("");
  const [duration, setDuration] = useState(60);
  const [mode, setMode] = useState<"fixed" | "offers">("fixed");
  const [budget, setBudget] = useState("");
  const [photos, setPhotos] = useState<string[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const category = cats.data?.find((c) => c.id === categoryId);
  const zone = nearestZone(place[0], place[1]);
  const price = Number(budget) || 0;

  const addPhoto = async (files: FileList | null) => {
    if (!files?.[0]) return;
    try {
      const { url } = await api.upload(files[0]);
      setPhotos([...photos, url]);
    } catch (e) {
      setError((e as Error).message);
    }
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    if (!categoryId) return setError("Choisissez un service");
    if (mode === "fixed" && price <= 0) return setError("Indiquez votre prix");
    const at = later && date ? new Date(`${date}T${time || "09:00"}`).toISOString() : null;
    setBusy(true);
    try {
      const res = await api.createJob({
        category_id: categoryId,
        skill_id: skillId || null,
        title,
        description,
        latitude: place[0],
        longitude: place[1],
        address,
        zone,
        pricing_mode: mode,
        budget: price,
        scheduled_at: at,
        duration_minutes: duration,
        photos,
      });
      navigate(`/jobs/${res.job.id}`, { state: { notified: res.notified_workers } });
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <MapLayout
      map={
        <div className="relative h-full w-full">
          <MapView center={center} zoom={15} onMoveEnd={(lat, lng) => setPlace([lat, lng])} />
          {/* The pin stays in the middle; the map moves under it. */}
          <div className="pointer-events-none absolute left-1/2 top-1/2 z-[400] -translate-x-1/2 -translate-y-full">
            <div className="mj-pin" style={{ marginBottom: 6 }} />
          </div>
        </div>
      }
      chip={<span>📍 {zone}</span>}
      panel={
        <form onSubmit={submit} className="space-y-4">
          <div className="flex items-center justify-between">
            <h1 className="text-xl font-extrabold">Poster un job</h1>
            <button
              type="button"
              className="text-sm font-medium text-indigo-700"
              onClick={() =>
                currentPosition()
                  .then((p) => {
                    setCenter([p.lat, p.lng]);
                    setPlace([p.lat, p.lng]);
                  })
                  .catch((e) => setError(e.message))
              }
            >
              📍 Ma position
            </button>
          </div>
          <p className="text-sm text-slate-500">Déplacez la carte pour placer l'épingle sur le lieu du job.</p>
          <div className="grid grid-cols-3 gap-2" role="group" aria-label="Service">
            {cats.data?.map((c) => (
              <ServiceTile
                key={c.id}
                icon={c.icon}
                label={c.name}
                selected={categoryId === c.id}
                onClick={() => {
                  setCategoryId(c.id);
                  setSkillId(0);
                }}
              />
            ))}
          </div>
          {category && (
            <div className="flex flex-wrap gap-2" role="group" aria-label="Type de service">
              {category.skills.map((s) => (
                <button
                  type="button"
                  key={s.id}
                  className={chip(skillId === s.id)}
                  aria-pressed={skillId === s.id}
                  onClick={() => {
                    setSkillId(skillId === s.id ? 0 : s.id);
                    if (!title) setTitle(s.name);
                  }}
                >
                  {s.name}
                </button>
              ))}
            </div>
          )}
          <Field label="Titre">
            <Input placeholder="Ex. Installer Windows sur mon PC" value={title} onChange={(e) => setTitle(e.target.value)} required minLength={3} />
          </Field>
          <Field label="Détails (optionnel)">
            <Textarea rows={2} value={description} onChange={(e) => setDescription(e.target.value)} />
          </Field>
          <Field label="Adresse exacte" hint="Partagée uniquement avec le worker choisi">
            <Input placeholder="Rue, résidence, repère…" value={address} onChange={(e) => setAddress(e.target.value)} />
          </Field>
          <div className="flex flex-wrap gap-2" role="group" aria-label="Quand">
            <button type="button" className={chip(!later)} aria-pressed={!later} onClick={() => setLater(false)}>
              ⚡ Dès que possible
            </button>
            <button type="button" className={chip(later)} aria-pressed={later} onClick={() => setLater(true)}>
              📅 Planifier
            </button>
            {[30, 60, 120, 240].map((m) => (
              <button type="button" key={m} className={chip(duration === m)} aria-pressed={duration === m} onClick={() => setDuration(m)}>
                {m < 60 ? `${m} min` : `${m / 60} h`}
              </button>
            ))}
          </div>
          {later && (
            <div className="grid grid-cols-2 gap-2">
              <Input aria-label="Date" type="date" value={date} onChange={(e) => setDate(e.target.value)} required />
              <Input aria-label="Heure" type="time" value={time} onChange={(e) => setTime(e.target.value)} />
            </div>
          )}
          <div className="grid grid-cols-2 gap-2" role="group" aria-label="Prix">
            {(
              [
                ["fixed", "💰", "Prix fixe", price > 0 ? fcfa(price) : "Votre prix"],
                ["offers", "🤝", "Offres", "Proposez votre prix"],
              ] as const
            ).map(([m, icon, label, sub]) => (
              <button
                type="button"
                key={m}
                aria-pressed={mode === m}
                onClick={() => setMode(m)}
                className={`rounded-2xl p-3 text-left ${mode === m ? "bg-indigo-50 ring-2 ring-indigo-600" : "bg-slate-100 hover:bg-slate-200"}`}
              >
                <span className="text-xl">{icon}</span>
                <span className="block font-bold">{label}</span>
                <span className="block truncate text-sm text-slate-500">{sub}</span>
              </button>
            ))}
          </div>
          <Field label={mode === "fixed" ? "Prix en FCFA" : "Budget indicatif (optionnel)"}>
            <Input type="number" min={0} step={500} value={budget} onChange={(e) => setBudget(e.target.value)} />
          </Field>
          <div className="flex flex-wrap gap-2">
            {photos.map((p) => (
              <img key={p} src={mediaUrl(p)} className="h-14 w-14 rounded-lg object-cover" alt="" />
            ))}
            {photos.length < 6 && (
              <label className="flex h-14 cursor-pointer items-center gap-1 rounded-lg border border-dashed border-slate-300 px-3 text-sm text-slate-600">
                📷 Photo
                <input type="file" accept="image/*" className="sr-only" onChange={(e) => addPhoto(e.target.files)} />
              </label>
            )}
          </div>
          <ErrorText error={error} />
          <Button className="w-full py-3 text-base" disabled={busy}>
            {mode === "fixed" && price > 0 ? `Commander · ${fcfa(price)}` : "Commander"}
          </Button>
        </form>
      }
    />
  );
}
