"use client";

import dynamic from "next/dynamic";
import { useEffect, useMemo, useState, useSyncExternalStore } from "react";
import { FlatField } from "@/components/replay/FlatField";
import { Card, QUIET_BUTTON_CLASS } from "@/components/ui";
import { clockText, describePlay, drives, type Play, situation } from "@/lib/simGames";

/** The 3D stadium and three.js: fetched only when a reader opens it. */
const StadiumField = dynamic(() => import("@/components/replay/stadium/StadiumField").then((m) => m.StadiumField), { ssr: false });

/** Readers who ask for less motion are not offered the 3D view; the flat field shows the same snaps. */
const CALM = "(prefers-reduced-motion: reduce)";
function useMotionAllowed(): boolean {
  return useSyncExternalStore(
    (changed) => {
      const query = window.matchMedia(CALM);
      query.addEventListener("change", changed);
      return () => query.removeEventListener("change", changed);
    },
    () => !window.matchMedia(CALM).matches,
    () => false
  );
}

/**
 * Steps through a simulated game. It never starts by itself: the reader presses Play, and can pause,
 * step or drag. The arrow keys work on the slider like on any other. Before the script loads, or
 * without it, the first snap is drawn and the play list below the replay has the whole game.
 */
export interface GameReplayProps {
  plays: Play[];
  names: Record<string, string>;
  awayId: string;
  homeId: string;
  awayName: string;
  homeName: string;
}

const STEP_MS = 1700;

export function GameReplay({ plays, names, awayId, homeId, awayName, homeName }: GameReplayProps) {
  const [at, setAt] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [stadium, setStadium] = useState(false);
  const [failed, setFailed] = useState(false);
  const [stepping, setStepping] = useState(false);
  const [turn, setTurn] = useState(0);      // counts presses, so the stadium acts a snap again after it has finished
  const motion = useMotionAllowed();
  const solid = stadium && motion && !failed;
  const all = useMemo(() => drives(plays), [plays]);
  const now = plays[at]!;
  const drive = all.find((d) => at >= d.first && at < d.first + d.count)!;
  const last = plays.length - 1;

  useEffect(() => {
    if (!playing || solid) return;      // the stadium says itself when a snap is over
    const id = window.setTimeout(() => (at < last ? setAt(at + 1) : setPlaying(false)), STEP_MS);
    return () => window.clearTimeout(id);
  }, [playing, solid, at, last]);
  useEffect(() => {
    const stop = () => document.hidden && setPlaying(false);
    document.addEventListener("visibilitychange", stop);
    return () => document.removeEventListener("visibilitychange", stop);
  }, []);

  const go = (i: number, step = false) => {
    setPlaying(false);
    setStepping(step);
    setTurn(turn + 1);
    setAt(Math.min(last, Math.max(0, i)));
  };
  const text = describePlay(now, (id) => names[id] ?? "A player");
  const where = situation(now, awayId, homeId);
  const label = `${now.ball === "away" ? awayName : homeName} ball, ${where}. ${text}`;
  const over = () => {
    if (!playing) return;
    if (at < last) setAt(at + 1);
    else setPlaying(false);
  };
  return (
    <Card pad="none" data-replay="player" className="w-full overflow-hidden lg:max-w-4xl">
      <div className="flex items-center justify-between gap-control px-4 py-3">
        <span className="wdth-expanded num text-xl font-extrabold">
          <abbr title={awayName} className="no-underline">{awayId}</abbr> {now.away}
        </span>
        <span className="num text-sm text-ink-2">{clockText(now)}</span>
        <span className="wdth-expanded num text-xl font-extrabold">
          {now.home} <abbr title={homeName} className="no-underline">{homeId}</abbr>
        </span>
      </div>
      {solid ? (
        <StadiumField plays={plays} at={at} animate={playing || stepping} turn={turn} awayId={awayId} homeId={homeId} label={label} onEnd={over} onFail={() => setFailed(true)} />
      ) : (
        <FlatField plays={plays} drive={drive} at={at} awayId={awayId} homeId={homeId} label={label} />
      )}
      <div className="flex flex-col gap-control p-4">
        <p aria-live={playing ? "off" : "polite"} data-replay="text" className="min-h-12">
          <strong>{where}.</strong> {text}
        </p>
        <label className="flex flex-col gap-snug text-sm text-ink-2">
          Snap {at + 1} of {plays.length}
          <input type="range" min={0} max={last} value={at} onChange={(e) => go(Number(e.target.value))} aria-valuetext={`${clockText(now)}, ${where}`} className="h-11 w-full" style={{ accentColor: "var(--market)" }} />
        </label>
        <div className="flex flex-wrap gap-snug">
          <button type="button" className={QUIET_BUTTON_CLASS} onClick={() => go(at - 1)} disabled={at === 0}>
            Back
          </button>
          <button
            type="button"
            className={QUIET_BUTTON_CLASS}
            onClick={() => {
              if (at === last) setAt(0);
              setStepping(false);
              setTurn(turn + 1);
              setPlaying(!playing);
            }}
          >
            {playing ? "Pause" : "Play"}
          </button>
          <button type="button" className={QUIET_BUTTON_CLASS} onClick={() => go(at + 1, true)} disabled={at === last}>
            Next
          </button>
          <button type="button" className={QUIET_BUTTON_CLASS} onClick={() => go(drive.first + drive.count)} disabled={drive.first + drive.count > last}>
            Next possession
          </button>
          {motion && !failed ? (
            <button type="button" className={QUIET_BUTTON_CLASS} onClick={() => setStadium(!stadium)}>
              {solid ? "Flat field" : "Watch in 3D"}
            </button>
          ) : null}
        </div>
        {solid ? <p className="text-sm text-muted">The line, the yards and the result are simulated. Where each player runs is illustration.</p> : null}
        {failed ? <p role="status" className="text-sm text-muted">This browser could not draw the 3D view, so the flat field is shown.</p> : null}
      </div>
    </Card>
  );
}
