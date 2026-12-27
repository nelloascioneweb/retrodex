/*
** Smooth movement (motion.h of the iOS engine) on a map drawn the way the
** CustomTilemap of Essentials 16 to 19 draws it: one sprite per tree or roof
** tile, handed out again in list order at every frame, and one picture for
** the ground, changed for another when its edge is reached.
**
** At every picture shown in between two frames of the game, all that belongs
** to the map has to be moved back by the same number of pixels. A tile that is
** not shows a line of ground through a tree (seen on an iPad with 0.2.22).
**
**   c++ -std=c++14 -I <mkxp-z>/src/display tiles.cpp -o tiles && ./tiles
**   ./tiles own    each sprite by its own past only, as 0.2.22 did: has to fail
*/

#include "motion.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

namespace Motion
{
	unsigned int frame = 1;
	float back = 0;
	bool active = false;
	Crowd crowd;
}

static const int TILE = 32, W = 512, H = 384, MAP = 90, LAYERS = 3;

struct Sprite
{
	Motion::Body body;
	Motion::Point alone;
	const void *picture = 0;
	int tile = 0, x = 0, y = 0;
	bool visible = false;
};

static int tilesAt[MAP][MAP][LAYERS];
static char tileset, ground[2], hero, person;
static const void *viewport = &tileset;
static bool own;

static void place(Sprite &s, const void *picture, int tile, int x, int y)
{
	s.picture = picture;
	s.tile = tile;
	s.x = x;
	s.y = y;
	s.visible = true;
}

/* What Sprite::prepare does */
static void prepare(Sprite &s)
{
	if (!s.visible)
		return;
	if (own)
	{
		s.alone.set(s.x, s.y);
		return;
	}
	const Motion::Crowd::What what = { viewport, s.picture, s.tile % 8 * TILE, s.tile / 8 * TILE, TILE, TILE };
	s.body.set(s.x, s.y, what);
}

static void offset(const Sprite &s, int &x, int &y)
{
	if (own)
	{
		x = s.alone.offX();
		y = s.alone.offY();
	}
	else
		s.body.offset(viewport, x, y);
}

int main(int argc, char **argv)
{
	own = argc > 1 && !strcmp(argv[1], "own");
	Motion::active = true;
	srand(7);

	/* A wood: many of few kinds of tile, on all layers */
	for (int x = 0; x < MAP; ++x)
		for (int y = 0; y < MAP; ++y)
			for (int z = 0; z < LAYERS; ++z)
				tilesAt[x][y][z] = rand() % 3 ? 1 + rand() % 6 : 0;

	std::vector<Sprite> tiles;
	Sprite groundSprite, heroSprite, people[3];
	int ox = 20 * TILE, oy = 20 * TILE, groundX = ox - 160, groundY = oy - 160, picture = 0;
	int wrong = 0, shown = 0, worst = 0;
	const float backs[] = { 1 / 3.f, 0.5f, 2 / 3.f };

	/* Walks and runs in the four directions, then across; stands in between */
	const int walk[][3] = { {0, 4, 70}, {0, 0, 5}, {4, 0, 70}, {0, -4, 70}, {-4, 0, 70}, {0, 0, 3},
	                        {0, 8, 60}, {8, 0, 60}, {0, -8, 40}, {-8, 0, 40}, {4, 4, 50}, {-4, 4, 40},
	                        {0, 12, 30}, {12, 0, 30}, {0, 0, 4}, {0, -4, 33}, {4, 0, 9}, {0, 4, 9} };

	for (const int *leg : walk)
	{
		for (int step = 0; step < leg[2]; ++step, ++Motion::frame)
		{
			const int dx = leg[0], dy = leg[1];
			ox += dx;
			oy += dy;

			/* The ground: a picture larger than the screen, drawn anew a tile
			 * further on when the screen gets to its edge */
			if (ox - groundX < TILE) { groundX -= TILE; picture ^= 1; }
			if (oy - groundY < TILE) { groundY -= TILE; picture ^= 1; }
			if (ox - groundX + W > W + 320 - TILE) { groundX += TILE; picture ^= 1; }
			if (oy - groundY + H > H + 320 - TILE) { groundY += TILE; picture ^= 1; }
			place(groundSprite, &ground[picture], 0, groundX - ox, groundY - oy);

			/* CustomTilemap#refresh */
			size_t count = 0;
			for (int z = 0; z < LAYERS; ++z)
				for (int y = oy / TILE - 1; y <= (oy + H) / TILE + 1; ++y)
					for (int x = ox / TILE - 1; x <= (ox + W) / TILE + 1; ++x)
					{
						if (!tilesAt[x][y][z])
							continue;
						if (count == tiles.size())
							tiles.push_back(Sprite());
						place(tiles[count++], &tileset, tilesAt[x][y][z], x * TILE - ox, y * TILE - oy);
					}
			for (size_t i = count; i < tiles.size(); ++i)
				tiles[i].visible = false;

			/* The player in the middle; people standing on the map */
			place(heroSprite, &hero, 0, W / 2, H / 2);
			for (int i = 0; i < 3; ++i)
				place(people[i], &person, i, (25 + 9 * i) * TILE - ox, (24 + 7 * i) * TILE - oy);

			for (Sprite &s : tiles) prepare(s);
			prepare(groundSprite);
			prepare(heroSprite);
			for (Sprite &s : people) prepare(s);

			if (Motion::frame < 3)
				continue;

			for (float back : backs)
			{
				Motion::back = back;
				const int wantX = (int) lroundf(dx * back), wantY = (int) lroundf(dy * back);
				int x, y, bad = 0;

				for (const Sprite &s : tiles)
				{
					if (!s.visible) continue;
					offset(s, x, y);
					bad += x != wantX || y != wantY;
				}
				offset(groundSprite, x, y);
				bad += x != wantX || y != wantY;
				for (const Sprite &s : people)
				{
					offset(s, x, y);
					bad += x != wantX || y != wantY;
				}
				offset(heroSprite, x, y);
				bad += x || y;

				++shown;
				wrong += bad > 0;
				if (bad > worst) worst = bad;
			}
			Motion::back = 0;
		}
	}

	printf("%s: %d pictures in between, %d with something out of place (%d sprites at most)\n",
	       own ? "own past only" : "with the crowd", shown, wrong, worst);
	return wrong ? 1 : 0;
}
