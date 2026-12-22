# Simulate a mixed design
library(tidyverse)

dfm <- sim_design(
  within = list(game = c("game1", "game2")),
  n = 15,
  long = TRUE
)

dfm |>
  group_by(controller, game) |>
  summarize(mean = mean(time), sd = sd(time))

m <- lmer(wpm ~ cond + (1 | user_id), data = my_df)
if (p < 0.05) print("significant")
square <- function(x) x^2
