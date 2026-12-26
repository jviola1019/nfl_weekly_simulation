CREATE TABLE "play_summaries" (
	"run_id" text NOT NULL,
	"game_id" text NOT NULL,
	"engine" text NOT NULL,
	"n_sims" integer NOT NULL,
	"summary" jsonb NOT NULL,
	CONSTRAINT "play_summaries_run_id_game_id_pk" PRIMARY KEY("run_id","game_id")
);
--> statement-breakpoint
CREATE TABLE "sim_games" (
	"run_id" text NOT NULL,
	"game_id" text NOT NULL,
	"sim_no" integer NOT NULL,
	"home_score" integer NOT NULL,
	"away_score" integer NOT NULL,
	"plays" jsonb NOT NULL,
	CONSTRAINT "sim_games_run_id_game_id_sim_no_pk" PRIMARY KEY("run_id","game_id","sim_no")
);
--> statement-breakpoint
ALTER TABLE "play_summaries" ADD CONSTRAINT "play_summaries_run_id_model_runs_run_id_fk" FOREIGN KEY ("run_id") REFERENCES "public"."model_runs"("run_id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "play_summaries" ADD CONSTRAINT "play_summaries_game_id_games_game_id_fk" FOREIGN KEY ("game_id") REFERENCES "public"."games"("game_id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sim_games" ADD CONSTRAINT "sim_games_run_id_model_runs_run_id_fk" FOREIGN KEY ("run_id") REFERENCES "public"."model_runs"("run_id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sim_games" ADD CONSTRAINT "sim_games_game_id_games_game_id_fk" FOREIGN KEY ("game_id") REFERENCES "public"."games"("game_id") ON DELETE no action ON UPDATE no action;