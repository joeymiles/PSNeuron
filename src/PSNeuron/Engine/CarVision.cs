// The experiments of the car vision course. Each pair shows a simple idea, where it breaks, and what fixes it.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace PSNeuron
{
    /// <summary>Stages 1 and 2: one forward camera with a small real picture, and three questions about it.</summary>
    public static class Highway
    {
        public const int Wide = 20, High = 14;
        public static readonly string[] Questions = { "lane", "car", "light" };

        public sealed class View { public double Drift; public bool Car, Red, Light; public double CarX, CarSize, LightX; }

        public static View Random(Random r)
        {
            return new View
            {
                Drift = r.NextDouble() * 2 - 1, Car = r.Next(2) == 1, CarX = r.NextDouble() * 0.5 - 0.25, CarSize = 0.5 + r.NextDouble() * 0.5,
                Light = r.NextDouble() < 0.8, Red = r.Next(2) == 1, LightX = r.NextDouble() * 6 - 3
            };
        }

        /// <summary>Drift from the middle of the lane (0 left, 1 right), a car ahead, a red light.</summary>
        public static float[] Answers(View v) { return new[] { (float)(0.5 + v.Drift / 2), v.Car ? 1f : 0f, v.Light && v.Red ? 1f : 0f }; }

        public static float[] Picture(View v, Random r)
        {
            var p = new float[Wide * High];
            const int horizon = 5;
            for (int y = 0; y < High; y++)
                for (int x = 0; x < Wide; x++)
                {
                    double light = y < horizon ? 0.42 : 0.16;
                    if (y >= horizon)
                    {
                        // The lane lines spread out from the horizon towards us, and shift when we drift.
                        double near = (y - horizon + 1.0) / (High - horizon), middle = Wide / 2.0 - 0.5 - v.Drift * 4 * near;
                        foreach (int side in new[] { -1, 1 }) light += 0.75 * Math.Max(0, 1 - Math.Abs(x - (middle + side * 8.5 * near)) / 0.9);
                    }
                    p[y * Wide + x] = (float)light;
                }
            if (v.Car)
            {
                double size = 2 + 3 * v.CarSize, mid = Wide / 2.0 + v.CarX * 6, bottom = horizon + 1 + size;
                for (int y = 0; y < High; y++) for (int x = 0; x < Wide; x++)
                    if (y <= bottom && y > bottom - size * 0.8 && Math.Abs(x + 0.5 - mid) < size * 0.6) p[y * Wide + x] = y > bottom - 1.2 ? 0.03f : 0.62f;
            }
            if (v.Light)
            {
                int cx = (int)Math.Round(Wide / 2.0 + v.LightX);
                for (int y = 0; y < 4; y++) for (int x = cx - 1; x <= cx + 1; x++) p[y * Wide + x] = 0.05f;
                p[(v.Red ? 0 : 3) * Wide + cx] = 1f; // red is the top lamp, green the bottom one
            }
            for (int i = 0; i < p.Length; i++) p[i] = (float)Math.Clamp(p[i] + (r.NextDouble() - 0.5) * 0.08, 0, 1);
            return p;
        }

        /// <summary>Pictures with the answers to the chosen questions.</summary>
        public static Dataset Make(int count, int seed, int[] questions)
        {
            var r = new Random(seed);
            var x = new float[count][];
            var y = new float[count][];
            for (int i = 0; i < count; i++)
            {
                View v = Random(r);
                float[] all = Answers(v);
                x[i] = Picture(v, r);
                y[i] = questions.Select(q => all[q]).ToArray();
            }
            return new Dataset(x, y);
        }

        public static bool Right(int question, float said, float truth)
        {
            return question == 0 ? Math.Abs(said - truth) < 0.1 : (said >= 0.5f) == (truth >= 0.5f);
        }

        /// <summary>Multiplications for one picture.</summary>
        public static int Work(FastNetwork n) { int[] s = n.GetSizes(); int sum = 0; for (int i = 1; i < s.Length; i++) sum += s[i - 1] * s[i]; return sum; }
    }

    /// <summary>Stage 3: every camera reports what it sees on its own, and hand-written rules combine the reports.</summary>
    public sealed class SeparateCameras
    {
        public FastNetwork Network { get; private set; }
        Dataset data;

        public SeparateCameras(int seed) { Network = new FastNetwork(new[] { Road.Pixels, 32, 5 }, "tanh", "Sigmoid", 0.05f, seed); }

        /// <summary>One camera's view and the vehicle that fills most of it: there or not, where, truck, sideways.</summary>
        public void MakeData(int scenes, int seed)
        {
            var r = new Random(seed);
            var x = new List<float[]>();
            var y = new List<float[]>();
            for (int i = 0; i < scenes; i++)
            {
                List<Vehicle> scene = Road.Scene(r, 3, 0);
                float[] row = Road.See(scene, 0);
                int camera = r.Next(Road.Cameras);
                x.Add(Part(row, camera));
                Vehicle v = Biggest(scene, camera);
                if (v == null) { y.Add(new[] { 0f, 0.5f, 0.5f, 0.5f, 0.5f }); continue; }
                double a = -Turn(camera), side = v.X * Math.Cos(a) + v.Y * Math.Sin(a), ahead = -v.X * Math.Sin(a) + v.Y * Math.Cos(a);
                bool across = v.Sideways ^ (camera % 4 == 2);
                y.Add(new[] { 1f, (float)Math.Clamp(0.5 + side / 32, 0, 1), (float)Math.Clamp(ahead / 20, 0, 1), v.Truck ? 1f : 0f, across ? 1f : 0f });
            }
            data = new Dataset(x.ToArray(), y.ToArray());
        }

        public Dataset Data { get { return data; } }

        static double Turn(int camera) { return camera * 2 * Math.PI / Road.Cameras; }
        static float[] Part(float[] row, int camera) { var p = new float[Road.Pixels]; Array.Copy(row, camera * Road.Pixels, p, 0, Road.Pixels); return p; }

        static Vehicle Biggest(List<Vehicle> scene, int camera)
        {
            var count = new int[scene.Count];
            for (int p = 0; p < Road.Pixels; p++)
            {
                double a = Road.Direction(camera * Road.Pixels + p), best = 24;
                int who = -1;
                for (int i = 0; i < scene.Count; i++) { double d = scene[i].Hit(Math.Sin(a), Math.Cos(a)); if (d < best) { best = d; who = i; } }
                if (who >= 0) count[who]++;
            }
            int most = -1;
            for (int i = 0; i < count.Length; i++) if (count[i] > 0 && (most < 0 || count[i] > count[most])) most = i;
            return most < 0 ? null : scene[most];
        }

        /// <summary>Returns the map score, the average number of vehicles reported, and the average really there.</summary>
        public double[] Score(double joinWithin, int scenes, int seed)
        {
            var r = new Random(seed);
            var score = new MapScore();
            double said = 0, there = 0;
            for (int i = 0; i < scenes; i++)
            {
                List<Vehicle> scene = Road.Scene(r, 3, 0), found = Detect(Road.See(scene, 0), joinWithin);
                score.Add(Road.Map(found), Road.Map(scene));
                said += found.Count; there += scene.Count;
            }
            return new[] { score.Value, said / scenes, there / scenes };
        }

        /// <summary>What each camera thinks it sees, placed on the map. Two reports of one kind that are close become one.</summary>
        public List<Vehicle> Detect(float[] row, double joinWithin)
        {
            var found = new List<Vehicle>();
            for (int camera = 0; camera < Road.Cameras; camera++)
            {
                float[] o = Network.Predict(Part(row, camera));
                if (o[0] < 0.5f) continue;
                double side = (o[1] - 0.5) * 32, ahead = o[2] * 20, a = -Turn(camera);
                found.Add(new Vehicle
                {
                    X = side * Math.Cos(a) - ahead * Math.Sin(a), Y = side * Math.Sin(a) + ahead * Math.Cos(a),
                    Truck = o[3] >= 0.5f, Sideways = (o[4] >= 0.5f) ^ (camera % 4 == 2)
                });
            }
            for (int i = 0; i < found.Count; i++)
                for (int j = found.Count - 1; j > i; j--)
                    if (Math.Abs(found[i].X - found[j].X) + Math.Abs(found[i].Y - found[j].Y) < joinWithin)
                    {
                        found[i].X = (found[i].X + found[j].X) / 2; found[i].Y = (found[i].Y + found[j].Y) / 2;
                        found[i].Truck |= found[j].Truck;
                        found.RemoveAt(j);
                    }
            return found;
        }
    }

    /// <summary>Stage 5: a car drives along the road ahead and passes behind a parked truck.</summary>
    public sealed class Crossing
    {
        /// <summary>The network sees the three forward cameras and answers where on the road the car is.</summary>
        public const int Seen = 3 * Road.Pixels, Spots = 14, Frames = 8;
        public const double RoadY = 12, TruckY = 8;

        public double TruckX, CarX, Speed;
        /// <summary>The scene at a frame. Frame 0 is now, 1 is one frame ago.</summary>
        public List<Vehicle> At(double framesAgo)
        {
            var list = new List<Vehicle> { new Vehicle { Truck = true, Sideways = true, X = TruckX, Y = TruckY } };
            double x = CarX - Speed * framesAgo * Road.FrameSeconds;
            if (Math.Abs(x) < 22) list.Add(new Vehicle { Sideways = true, X = x, Y = RoadY, SpeedX = Speed });
            return list;
        }

        public static Crossing Random(Random r)
        {
            return new Crossing { TruckX = r.NextDouble() * 6 - 3, CarX = r.NextDouble() * 27 - 13.5, Speed = (5 + 4 * r.NextDouble()) * (r.Next(2) * 2 - 1) };
        }

        public static float[] Forward(float[] row) { var p = new float[Seen]; for (int i = 0; i < Seen; i++) p[i] = row[(i - Road.Pixels + Road.All) % Road.All]; return p; }

        /// <summary>The last frames side by side, newest first. This is the feature queue.</summary>
        public float[] Queue(int frames, double framesAgo)
        {
            var x = new float[Seen * frames];
            for (int f = 0; f < frames; f++) Forward(Road.See(At(framesAgo + f), 0)).CopyTo(x, f * Seen);
            return x;
        }

        public static int Spot(double x) { return Math.Clamp((int)Math.Floor((x + Spots) / 2), 0, Spots - 1); }
        public static double SpotCenter(int i) { return i * 2 - Spots + 1; }

        /// <summary>True when no camera pixel shows the car.</summary>
        public bool Hidden(double framesAgo)
        {
            List<Vehicle> scene = At(framesAgo);
            if (scene.Count < 2) return true;
            for (int p = -Road.Pixels; p < 2 * Road.Pixels; p++)
                for (int s = -1; s <= 1; s++)
                {
                    double a = Road.Direction(p + s / 3.0), car = scene[1].Hit(Math.Sin(a), Math.Cos(a));
                    if (car < 24 && car < scene[0].Hit(Math.Sin(a), Math.Cos(a))) return false;
                }
            return true;
        }

        public static Dataset Make(int count, int frames, int seed)
        {
            var r = new Random(seed);
            var all = new Crossing[count];
            for (int i = 0; i < count; i++) all[i] = Random(r);
            var x = new float[count][];
            var y = new float[count][];
            Parallel.For(0, count, i =>
            {
                x[i] = all[i].Queue(frames, 0);
                y[i] = new float[Spots];
                y[i][Spot(all[i].CarX)] = 1;
            });
            return new Dataset(x, y);
        }

        /// <summary>How often the answer is at most one spot (2 meters) off, for visible and for hidden cars.</summary>
        public static double[] Score(FastNetwork net, int frames, int count, int seed)
        {
            var r = new Random(seed);
            double[] right = new double[2], all = new double[2];
            for (int i = 0; i < count; i++)
            {
                Crossing c = Random(r);
                int k = c.Hidden(0) ? 1 : 0;
                all[k]++;
                if (Math.Abs(FastNetwork.Largest(net.Predict(c.Queue(frames, 0))) - Spot(c.CarX)) <= 1) right[k]++;
            }
            return new[] { right[0] / Math.Max(1, all[0]), right[1] / Math.Max(1, all[1]), all[1] / count };
        }
    }

    /// <summary>Stage 4: scenes and scores for the network that draws the map itself.</summary>
    public static class MapLesson
    {
        /// <summary>Camera rows with their maps. With turned above 0, every car's cameras sit a little differently.</summary>
        public static Dataset Make(int count, int seed, double turned, bool straighten)
        {
            var r = new Random(seed);
            var x = new float[count][];
            var y = new float[count][];
            for (int i = 0; i < count; i++)
            {
                List<Vehicle> scene = Road.Scene(r, 3, 0);
                double t = (r.NextDouble() * 2 - 1) * turned;
                x[i] = Road.See(scene, t);
                if (straighten) x[i] = Road.Straighten(x[i], t);
                y[i] = Road.Map(scene);
            }
            return new Dataset(x, y);
        }

        public static double Score(AttentionMap net, Dataset data)
        {
            var score = new MapScore();
            for (int i = 0; i < data.Count; i++) score.Add(net.Predict(data.Inputs[i]), data.Targets[i]);
            return score.Value;
        }
    }
}
