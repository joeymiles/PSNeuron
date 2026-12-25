// A tiny flat world for the car vision course: a car in the middle, other vehicles around it, and
// eight cameras that each see one row of eight pixels. It is made up, and far simpler than a real road.
using System;
using System.Collections.Generic;

namespace PSNeuron
{
    /// <summary>A car or truck seen from above. Positions are in meters, with our own car at 0, 0 facing up.</summary>
    public sealed class Vehicle
    {
        public double X, Y, SpeedX, SpeedY;
        /// <summary>True when it points left and right instead of up and down.</summary>
        public bool Sideways, Truck;

        public double Length { get { return Truck ? 11 : 4.6; } }
        public double Width { get { return Truck ? 2.6 : 2; } }
        public double Tall { get { return Truck ? 3.5 : 1.5; } }
        public double HalfX { get { return (Sideways ? Length : Width) / 2; } }
        public double HalfY { get { return (Sideways ? Width : Length) / 2; } }
        public bool Moving { get { return SpeedX != 0 || SpeedY != 0; } }

        public Vehicle After(double seconds)
        {
            var v = (Vehicle)MemberwiseClone();
            v.X += SpeedX * seconds;
            v.Y += SpeedY * seconds;
            return v;
        }

        public bool Touches(Vehicle o, double gap)
        {
            return Math.Abs(X - o.X) < HalfX + o.HalfX + gap && Math.Abs(Y - o.Y) < HalfY + o.HalfY + gap;
        }

        /// <summary>How far a ray from our car travels before it meets this vehicle, or infinity.</summary>
        public double Hit(double dx, double dy)
        {
            double near = 0, far = double.PositiveInfinity;
            return Narrow(dx, X, HalfX, ref near, ref far) && Narrow(dy, Y, HalfY, ref near, ref far) && near <= far ? near : double.PositiveInfinity;
        }

        /// <summary>Keeps the part of the ray that is between two sides of the vehicle. False when it passes beside it.</summary>
        static bool Narrow(double step, double middle, double half, ref double near, ref double far)
        {
            if (Math.Abs(step) < 1e-9) return Math.Abs(middle) <= half;
            double p = (middle - half) / step, q = (middle + half) / step;
            near = Math.Max(near, Math.Min(p, q));
            far = Math.Min(far, Math.Max(p, q));
            return true;
        }
    }

    public static class Road
    {
        public const int Cameras = 8, Pixels = 8, All = Cameras * Pixels;
        /// <summary>The map is Cells x Cells squares and reaches Reach meters each way.</summary>
        public const int Cells = 10;
        public const double Reach = 16;
        public const double FrameSeconds = 0.4;

        // ---- making scenes -------------------------------------------------

        public static List<Vehicle> Scene(Random random, int most, double movingShare)
        {
            var own = new Vehicle();
            var scene = new List<Vehicle>();
            int wanted = 1 + random.Next(most);
            for (int tries = 0; scene.Count < wanted && tries < 200; tries++)
            {
                var v = new Vehicle { Truck = random.NextDouble() < 0.4, Sideways = random.NextDouble() < 0.5, X = random.NextDouble() * 25 - 12.5, Y = random.NextDouble() * 25 - 12.5 };
                if (random.NextDouble() < movingShare)
                {
                    double speed = (3 + 5 * random.NextDouble()) * (random.Next(2) * 2 - 1);
                    if (v.Sideways) v.SpeedX = speed; else v.SpeedY = speed;
                }
                if (v.Touches(own, 1) || scene.Exists(o => v.Touches(o, 0.8))) continue;
                scene.Add(v);
            }
            return scene;
        }

        // ---- cameras -------------------------------------------------------

        /// <summary>
        /// What all cameras see, left to right around the car. A pixel says how tall the thing in that
        /// direction looks: 0 for nothing, up to 1 for tall or very close. turned is how far the cameras
        /// are rotated from where they should be, in degrees.
        /// </summary>
        public static float[] See(List<Vehicle> scene, double turned)
        {
            var row = new float[All];
            for (int p = 0; p < All; p++)
                for (int s = 0; s < 3; s++)
                {
                    double a = Direction(p + (s - 1) / 3.0) + turned * Math.PI / 180, dx = Math.Sin(a), dy = Math.Cos(a), best = double.PositiveInfinity, tall = 0;
                    foreach (Vehicle v in scene) { double d = v.Hit(dx, dy); if (d < best) { best = d; tall = v.Tall; } }
                    if (best < 24) row[p] += (float)Math.Min(1, 2.4 * tall / Math.Max(1, best)) / 3;
                }
            return row;
        }

        /// <summary>The direction pixel p looks in, clockwise from straight ahead. Camera 0 looks forward.</summary>
        public static double Direction(double p) { return (p + 0.5 - Pixels / 2.0) / All * 2 * Math.PI; }

        /// <summary>Moves the picture to where a perfectly mounted camera would have seen it.</summary>
        public static float[] Straighten(float[] row, double turned)
        {
            double shift = -turned / 360 * All;
            var result = new float[All];
            for (int p = 0; p < All; p++)
            {
                double from = p + shift;
                int a = (int)Math.Floor(from);
                float t = (float)(from - a);
                result[p] = row[((a % All) + All) % All] * (1 - t) + row[(((a + 1) % All) + All) % All] * t;
            }
            return result;
        }

        // ---- the map -------------------------------------------------------

        public static double CellCenter(int i) { return ((i + 0.5) / Cells * 2 - 1) * Reach; }

        public static int CellAt(double x, double y)
        {
            int c = (int)Math.Floor((x + Reach) / Reach / 2 * Cells), r = (int)Math.Floor((Reach - y) / Reach / 2 * Cells);
            return Math.Clamp(r, 0, Cells - 1) * Cells + Math.Clamp(c, 0, Cells - 1);
        }

        /// <summary>Marks a square when a vehicle covers a good part of it. Row 0 is the far end, ahead of us.</summary>
        public static float[] Map(IEnumerable<Vehicle> scene)
        {
            var map = new float[Cells * Cells];
            double half = Reach / Cells;
            foreach (Vehicle v in scene)
                for (int r = 0; r < Cells; r++)
                    for (int c = 0; c < Cells; c++)
                    {
                        double x = CellCenter(c), y = -CellCenter(r);
                        double w = Math.Min(x + half, v.X + v.HalfX) - Math.Max(x - half, v.X - v.HalfX);
                        double h = Math.Min(y + half, v.Y + v.HalfY) - Math.Max(y - half, v.Y - v.HalfY);
                        if (w > 0 && h > 0 && w * h > 0.3 * 4 * half * half) map[r * Cells + c] = 1;
                    }
            return map;
        }
    }

    /// <summary>Counts squares to score maps: 1 when every square is right, 0 when no occupied one is.</summary>
    public sealed class MapScore
    {
        int hit, extra, missed;
        public void Add(float[] guess, float[] truth)
        {
            for (int i = 0; i < truth.Length; i++)
            {
                bool g = guess[i] >= 0.5f, t = truth[i] >= 0.5f;
                if (g && t) hit++; else if (g) extra++; else if (t) missed++;
            }
        }
        public double Value { get { return hit == 0 ? 0 : 2.0 * hit / (2 * hit + extra + missed); } }
        public double Found { get { return hit + missed == 0 ? 0 : hit / (double)(hit + missed); } }
    }
}
