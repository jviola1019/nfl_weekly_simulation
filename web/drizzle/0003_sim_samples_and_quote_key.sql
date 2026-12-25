CREATE TABLE "sim_samples" (
	"run_id" text NOT NULL,
	"game_id" text NOT NULL,
	"sim_no" integer NOT NULL,
	"home_score" integer NOT NULL,
	"away_score" integer NOT NULL,
	"stats" jsonb NOT NULL,
	CONSTRAINT "sim_samples_run_id_game_id_sim_no_pk" PRIMARY KEY("run_id","game_id","sim_no")
);
--> statement-breakpoint
ALTER TABLE "sim_samples" ADD CONSTRAINT "sim_samples_run_id_model_runs_run_id_fk" FOREIGN KEY ("run_id") REFERENCES "public"."model_runs"("run_id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sim_samples" ADD CONSTRAINT "sim_samples_game_id_games_game_id_fk" FOREIGN KEY ("game_id") REFERENCES "public"."games"("game_id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "odds_snapshots" ADD CONSTRAINT "odds_snapshots_quote_uk" UNIQUE NULLS NOT DISTINCT("game_id","market_id","venue_id","player_id","side","line","captured_at");