"use client";

import { useEffect, useRef, useState } from "react";
import { QUIET_BUTTON_CLASS } from "@/components/ui";
import type { Play } from "@/lib/simGames";
import { teamColors } from "@/lib/teams";
import { snapMotion } from "./motion";
import type { Palette, Stadium, View } from "./stadium";

/**
 * The same snap as the flat field, acted out in a Blender stadium. Nothing here loads until the reader
 * asks for it: three.js and the models are fetched when this mounts. It moves only while a snap plays,
 * stops when it leaves the screen, and hands back to the flat field if the browser cannot draw it.
 */
const TOKENS: Record<keyof Palette, string> = {
  sky: "--replay-sky", ground: "--replay-ground", turfA: "--turf-a", turfB: "--turf-b", paint: "--replay-paint", stand: "--replay-stand", wall: "--replay-wall", roof: "--replay-roof", rail: "--replay-rail",
  post: "--replay-post", pylon: "--replay-pylon", cloth: "--replay-cloth", gear: "--replay-gear", ball: "--replay-ball", scrimmage: "--field-market", firstDown: "--replay-post"
};
const VIEWS: { id: View; label: string }[] = [{ id: "behind", label: "Behind" }, { id: "sideline", label: "Sideline" }, { id: "high", label: "High" }];

export interface StadiumFieldProps {
  plays: readonly Play[];
  at: number;
  /** Act the snap out; otherwise show where it ended. */
  animate: boolean;
  /** Changes with every press, so the same snap can be acted out again. */
  turn: number;
  awayId: string;
  homeId: string;
  label: string;
  onEnd: () => void;
  onFail: () => void;
}

export function StadiumField({ plays, at, animate, turn, awayId, homeId, label, onEnd, onFail }: StadiumFieldProps) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const stadium = useRef<Stadium | null>(null);
  const callbacks = useRef({ onEnd, onFail });
  const [ready, setReady] = useState(false);
  const [view, setView] = useState<View>("behind");
  useEffect(() => {
    callbacks.current = { onEnd, onFail };
  });

  useEffect(() => {
    const el = canvas.current!;
    let gone = false;
    let visible = true;      // the reader may scroll on while the models load
    const load = async () => {
      const [{ createStadium }, { decodeModels }, response] = await Promise.all([import("./stadium"), import("./models"), fetch("/replay/models.bin")]);
      if (!response.ok) throw new Error(`models: ${response.status}`);
      const models = decodeModels(await response.arrayBuffer());
      if (gone) return;
      const css = getComputedStyle(document.documentElement);
      const token = (v: string) => css.getPropertyValue(v.replace(/^var\(|\)$/g, "")).trim();
      const side = (id: string) => {
        const c = teamColors(id);
        return { id, primary: token(c.primary), accent: token(c.accent), ink: token(c.ink) };
      };
      stadium.current = createStadium({
        canvas: el, models, away: side(awayId), home: side(homeId), font: getComputedStyle(document.body).fontFamily,
        palette: Object.fromEntries(Object.entries(TOKENS).map(([k, v]) => [k, token(v)])) as unknown as Palette, onEnd: () => callbacks.current.onEnd()
      });
      if (!visible) stadium.current.pause();
      setReady(true);
    };
    load().catch(() => {
      if (!gone) callbacks.current.onFail();
    });
    const lost = (e: Event) => {
      e.preventDefault();
      callbacks.current.onFail();
    };
    el.addEventListener("webglcontextlost", lost);
    const seen = new IntersectionObserver(([entry]) => {
      visible = entry!.isIntersecting;
      if (visible) stadium.current?.resume();
      else stadium.current?.pause();
    });
    seen.observe(el);
    return () => {
      gone = true;
      el.removeEventListener("webglcontextlost", lost);
      seen.disconnect();
      stadium.current?.dispose();
      stadium.current = null;
    };
  }, [awayId, homeId]);

  useEffect(() => {
    if (ready) stadium.current?.show(snapMotion(plays[at]!, at), animate);
  }, [ready, plays, at, animate, turn]);

  return (
    <div className="relative" data-replay="stadium" data-ready={ready}>
      <canvas ref={canvas} role="img" aria-label={label} className="block aspect-square w-full sm:aspect-video" style={{ background: "var(--turf-b)" }} />
      {ready ? null : <p className="absolute inset-x-0 top-4 text-center text-sm" style={{ color: "var(--turf-number)" }}>Loading the stadium</p>}
      <div role="group" aria-label="Camera" className="flex flex-wrap gap-snug px-4 pt-4">
        {VIEWS.map((v) => (
          <button
            key={v.id}
            type="button"
            aria-pressed={view === v.id}
            className={`${QUIET_BUTTON_CLASS} aria-pressed:border-ink aria-pressed:font-semibold`}
            onClick={() => {
              setView(v.id);
              stadium.current?.view(v.id);
            }}
          >
            {v.label}
          </button>
        ))}
      </div>
    </div>
  );
}
