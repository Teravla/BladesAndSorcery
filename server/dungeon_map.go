package main

import (
	"math"
	"math/rand/v2"
	"sort"

	"github.com/fogleman/delaunay"
)

type mapRoom struct {
	ID         int       `json:"id"`
	X          int       `json:"x"`
	Y          int       `json:"y"`
	Width      int       `json:"width"`
	Height     int       `json:"height"`
	Neighbors  []int     `json:"neighbors"`
	Difficulty string    `json:"difficulty"`
	Density    string    `json:"density"`
	Treasure   string    `json:"treasure"`
	Cleared    bool      `json:"cleared"`
	Corridor   []mapTile `json:"corridor,omitempty"`
}

type mapTile struct {
	X      int `json:"x"`
	Y      int `json:"y"`
	Width  int `json:"width"`
	Height int `json:"height"`
}

type mapEdge struct {
	a, b   int
	length float64
}

func generateDungeonMap(count int) []mapRoom {
	count = max(1, count)
	cells := make([]mapRoom, 0, max(150, count))
	for index := 0; index < cap(cells); index++ {
		width := min(10, 2+int(math.Abs(rand.NormFloat64())*2.5))
		height := min(10, 2+int(math.Abs(rand.NormFloat64())*2.5))
		width = min(width, height*2)
		height = min(height, width*2)
		originX, originY := rand.IntN(41)-20, rand.IntN(41)-20
		cell := mapRoom{X: originX, Y: originY, Width: width, Height: height}
		for radius := 0; ; radius++ {
			placed := false
			for dx := -radius; dx <= radius && !placed; dx++ {
				for dy := -radius; dy <= radius; dy++ {
					if max(absInt(dx), absInt(dy)) != radius {
						continue
					}
					cell.X, cell.Y = originX+dx, originY+dy
					overlaps := false
					for _, other := range cells {
						if cell.X < other.X+other.Width && other.X < cell.X+cell.Width &&
							cell.Y < other.Y+other.Height && other.Y < cell.Y+cell.Height {
							overlaps = true
							break
						}
					}
					if !overlaps {
						placed = true
						break
					}
				}
			}
			if placed {
				break
			}
		}
		cells = append(cells, cell)
	}
	sort.Slice(cells, func(left, right int) bool {
		return cells[left].Width*cells[left].Height > cells[right].Width*cells[right].Height
	})
	rooms := cells[:count]
	points := make([]delaunay.Point, count)
	for index := range rooms {
		room := &rooms[index]
		room.ID = index
		room.Neighbors = []int{}
		room.Difficulty = []string{"faible", "moyenne", "élevée"}[rand.IntN(3)]
		room.Density = []string{"peu nombreux", "nombreux"}[rand.IntN(2)]
		room.Treasure = "ordinaire"
		if room.Difficulty == "élevée" && rand.IntN(2) == 0 {
			room.Treasure = "rare"
		}
		points[index] = delaunay.Point{X: float64(room.X) + float64(room.Width)/2, Y: float64(room.Y) + float64(room.Height)/2}
	}
	var edges []mapEdge
	addEdge := func(a, b int) {
		if a > b {
			a, b = b, a
		}
		for _, edge := range edges {
			if edge.a == a && edge.b == b {
				return
			}
		}
		edges = append(edges, mapEdge{a, b, math.Hypot(points[a].X-points[b].X, points[a].Y-points[b].Y)})
	}
	if count >= 3 {
		triangles, err := delaunay.Triangulate(points)
		if err == nil {
			for index := 0; index < len(triangles.Triangles); index += 3 {
				for side := 0; side < 3; side++ {
					addEdge(triangles.Triangles[index+side], triangles.Triangles[index+(side+1)%3])
				}
			}
		}
	}
	if len(edges) == 0 {
		for index := 1; index < count; index++ {
			addEdge(index-1, index)
		}
	}
	sort.Slice(edges, func(left, right int) bool { return edges[left].length < edges[right].length })
	parent := make([]int, count)
	for index := range parent {
		parent[index] = index
	}
	root := func(index int) int {
		for parent[index] != index {
			index = parent[index]
		}
		return index
	}
	var remaining []mapEdge
	connect := func(edge mapEdge) {
		rooms[edge.a].Neighbors = append(rooms[edge.a].Neighbors, edge.b)
		rooms[edge.b].Neighbors = append(rooms[edge.b].Neighbors, edge.a)
		start, end := points[edge.a], points[edge.b]
		for _, cell := range cells[count:] {
			left, right := float64(cell.X), float64(cell.X+cell.Width)
			top, bottom := float64(cell.Y), float64(cell.Y+cell.Height)
			horizontal := start.Y >= top && start.Y <= bottom && max(start.X, end.X) >= left && min(start.X, end.X) <= right
			vertical := end.X >= left && end.X <= right && max(start.Y, end.Y) >= top && min(start.Y, end.Y) <= bottom
			if horizontal || vertical {
				tile := mapTile{cell.X, cell.Y, cell.Width, cell.Height}
				if !containsTile(rooms[edge.a].Corridor, tile) {
					rooms[edge.a].Corridor = append(rooms[edge.a].Corridor, tile)
				}
			}
		}
	}
	for _, edge := range edges {
		first, second := root(edge.a), root(edge.b)
		if first == second {
			remaining = append(remaining, edge)
		} else {
			parent[first] = second
			connect(edge)
		}
	}
	rand.Shuffle(len(remaining), func(first, second int) { remaining[first], remaining[second] = remaining[second], remaining[first] })
	for _, edge := range remaining[:int(math.Ceil(float64(len(remaining))*0.15))] {
		connect(edge)
	}
	return rooms
}

func containsTile(tiles []mapTile, target mapTile) bool {
	for _, tile := range tiles {
		if tile == target {
			return true
		}
	}
	return false
}

func absInt(value int) int {
	if value < 0 {
		return -value
	}
	return value
}

func slicesContains(values []int, target int) bool {
	for _, value := range values {
		if value == target {
			return true
		}
	}
	return false
}

func farthestRoom(rooms []mapRoom) int {
	seen := map[int]bool{0: true}
	queue := []int{0}
	last := 0
	for len(queue) > 0 {
		last = queue[0]
		queue = queue[1:]
		for _, next := range rooms[last].Neighbors {
			if !seen[next] {
				seen[next] = true
				queue = append(queue, next)
			}
		}
	}
	return last
}

func (r *expedition) extendMap() {
	oldCount := len(r.Map)
	rooms := generateDungeonMap(12)
	maxX, minX := r.Map[0].X+r.Map[0].Width, rooms[0].X
	for _, room := range r.Map {
		maxX = max(maxX, room.X+room.Width)
	}
	for _, room := range rooms {
		minX = min(minX, room.X)
	}
	for index := range rooms {
		rooms[index].ID += oldCount
		rooms[index].X += maxX - minX + 8
		for tile := range rooms[index].Corridor {
			rooms[index].Corridor[tile].X += maxX - minX + 8
		}
		for neighbor := range rooms[index].Neighbors {
			rooms[index].Neighbors[neighbor] += oldCount
		}
	}
	markInfiniteBossRooms(rooms)
	r.Map[r.CurrentRoom].Neighbors = append(r.Map[r.CurrentRoom].Neighbors, oldCount)
	rooms[0].Neighbors = append(rooms[0].Neighbors, r.CurrentRoom)
	r.Map = append(r.Map, rooms...)
}

func markInfiniteBossRooms(rooms []mapRoom) {
	for index := range rooms {
		if rooms[index].ID%5 == 4 {
			rooms[index].Difficulty = "élevée"
			rooms[index].Treasure = "rare"
		}
	}
}
