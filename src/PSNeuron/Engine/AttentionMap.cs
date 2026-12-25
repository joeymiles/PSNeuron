// A small attention network. Every square of the map learns which camera pixels to look at.
// It is a one-block, much simplified cousin of the transformer: where a square looks depends only
// on directions, not on what is in the picture.
using System;
using System.Diagnostics;
using System.Linq;
using System.Numerics;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Threading.Tasks;

namespace PSNeuron
{
    public sealed class AttentionMap
    {
        const int P = Road.All, C = Road.Cells * Road.Cells, Waves = 8, Pos = 2 * Waves, Heads = 4, Key = 12, See = 5, Feature = 8, Extra = 3;
        const int Mixed = Heads * Feature + Extra, Hidden = 40;

        // Weights: what a pixel is worth, the questions the squares ask, the pixels' keys, and the final decision.
        readonly float[][] w = new float[8][];
        readonly float[][] first = new float[8][], second = new float[8][];
        const int Value = 0, ValueBias = 1, Query = 2, Keys = 3, Out1 = 4, Out1Bias = 5, Out2 = 6, Out2Bias = 7;
        readonly float[] pixelPlace = new float[P * Pos], cellPlace = new float[C * Pos], cellExtra = new float[C * Extra];
        readonly float[] look = new float[Heads * C * P];
        readonly Random random;
        int steps;

        public int Epoch { get; private set; }

        public AttentionMap(int seed)
        {
            random = new Random(seed);
            for (int p = 0; p < P; p++) Place(Road.Direction(p), pixelPlace, p);
            for (int c = 0; c < C; c++)
            {
                double x = Road.CellCenter(c % Road.Cells), y = -Road.CellCenter(c / Road.Cells), r = Math.Sqrt(x * x + y * y) / Road.Reach;
                Place(Math.Atan2(x, y), cellPlace, c);
                cellExtra[c * Extra] = (float)r; cellExtra[c * Extra + 1] = (float)(r * r); cellExtra[c * Extra + 2] = (float)(1 / (r + 0.2));
            }
            Fill(Value, See * Feature, See); Fill(ValueBias, Feature, 0);
            Fill(Query, Pos * Heads * Key, Pos); Fill(Keys, Pos * Heads * Key, Pos);
            Fill(Out1, Mixed * Hidden, Mixed); Fill(Out1Bias, Hidden, 0);
            Fill(Out2, Hidden, Hidden); Fill(Out2Bias, 1, 0);
            w[Out2Bias][0] = -2;
            Look();
        }

        // A direction written as waves, so that nearby directions get similar numbers.
        static void Place(double angle, float[] into, int row)
        {
            for (int k = 0; k < Waves; k++)
            {
                into[row * Pos + k] = (float)Math.Sin(angle * (k + 1));
                into[row * Pos + Waves + k] = (float)Math.Cos(angle * (k + 1));
            }
        }

        void Fill(int which, int count, int inputs)
        {
            w[which] = new float[count]; first[which] = new float[count]; second[which] = new float[count];
            if (inputs == 0) return;
            for (int i = 0; i < count; i++)
                w[which][i] = (float)(Math.Sqrt(-2 * Math.Log(1 - random.NextDouble())) * Math.Cos(2 * Math.PI * random.NextDouble()) / Math.Sqrt(inputs));
        }

        // ---- where to look ---------------------------------------------------

        static float[] Project(float[] places, int rows, float[] weights)
        {
            const int width = Heads * Key;
            var result = new float[rows * width];
            for (int r = 0; r < rows; r++)
                for (int i = 0; i < Pos; i++) Add(result.AsSpan(r * width, width), weights.AsSpan(i * width, width), places[r * Pos + i]);
            return result;
        }

        float[] queries, keys;
        void Look()
        {
            queries = Project(cellPlace, C, w[Query]);
            keys = Project(pixelPlace, P, w[Keys]);
            for (int h = 0; h < Heads; h++)
                for (int c = 0; c < C; c++)
                {
                    int at = (h * C + c) * P;
                    float max = float.MinValue, sum = 0;
                    for (int p = 0; p < P; p++)
                    {
                        float s = 0;
                        for (int d = 0; d < Key; d++) s += queries[(c * Heads + h) * Key + d] * keys[(p * Heads + h) * Key + d];
                        look[at + p] = s; max = Math.Max(max, s);
                    }
                    for (int p = 0; p < P; p++) sum += look[at + p] = MathF.Exp(look[at + p] - max);
                    for (int p = 0; p < P; p++) look[at + p] /= sum;
                }
        }

        /// <summary>How much a square of the map looks at each pixel. The shares add up to 1.</summary>
        public float[] LookOf(int cell)
        {
            var share = new float[P];
            for (int h = 0; h < Heads; h++) for (int p = 0; p < P; p++) share[p] += look[(h * C + cell) * P + p] / Heads;
            return share;
        }

        // ---- answering -------------------------------------------------------

        sealed class Work
        {
            public readonly float[] V = new float[P * Feature], Z = new float[C * Mixed], H = new float[C * Hidden], Y = new float[C];
            public readonly float[] DV = new float[P * Feature], DLook = new float[Heads * C * P];
            public readonly float[][] G = new float[8][];
        }

        void Forward(float[] x, Work k)
        {
            for (int p = 0; p < P; p++)
            {
                Span<float> v = k.V.AsSpan(p * Feature, Feature);
                w[ValueBias].AsSpan().CopyTo(v);
                for (int s = 0; s < See; s++) Add(v, w[Value].AsSpan(s * Feature, Feature), x[(p + s - See / 2 + P) % P]);
                for (int f = 0; f < Feature; f++) v[f] = MathF.Tanh(v[f]);
            }
            Array.Clear(k.Z, 0, k.Z.Length);
            for (int c = 0; c < C; c++)
            {
                for (int h = 0; h < Heads; h++)
                {
                    AddRows(k.Z.AsSpan(c * Mixed + h * Feature, Feature), k.V, look.AsSpan((h * C + c) * P, P));
                }
                cellExtra.AsSpan(c * Extra, Extra).CopyTo(k.Z.AsSpan(c * Mixed + Heads * Feature, Extra));
                Span<float> hidden = k.H.AsSpan(c * Hidden, Hidden);
                w[Out1Bias].AsSpan().CopyTo(hidden);
                AddRows(hidden, w[Out1], k.Z.AsSpan(c * Mixed, Mixed));
                float y = w[Out2Bias][0];
                for (int j = 0; j < Hidden; j++) { hidden[j] = MathF.Tanh(hidden[j]); y += hidden[j] * w[Out2][j]; }
                k.Y[c] = 1 / (1 + MathF.Exp(-y));
            }
        }

        public float[] Predict(float[] row)
        {
            var k = new Work();
            Forward(row, k);
            return k.Y;
        }

        // ---- learning --------------------------------------------------------

        void Backward(float[] x, float[] target, Work k)
        {
            Forward(x, k);
            Array.Clear(k.DV, 0, k.DV.Length);
            Span<float> dh = stackalloc float[Hidden], dz = stackalloc float[Mixed];
            for (int c = 0; c < C; c++)
            {
                float d = (k.Y[c] - target[c]) / C;
                k.G[Out2Bias][0] += d;
                ReadOnlySpan<float> hidden = k.H.AsSpan(c * Hidden, Hidden);
                Add(k.G[Out2], hidden, d);
                for (int j = 0; j < Hidden; j++) dh[j] = d * w[Out2][j] * (1 - hidden[j] * hidden[j]);
                Add(k.G[Out1Bias], dh, 1);
                for (int i = 0; i < Mixed; i++)
                {
                    dz[i] = Dot(w[Out1].AsSpan(i * Hidden, Hidden), dh);
                    Add(k.G[Out1].AsSpan(i * Hidden, Hidden), dh, k.Z[c * Mixed + i]);
                }
                for (int h = 0; h < Heads; h++)
                {
                    ReadOnlySpan<float> part = dz.Slice(h * Feature, Feature);
                    int at = (h * C + c) * P;
                    Share(k.DV, k.DLook.AsSpan(at, P), k.V, look.AsSpan(at, P), part);
                }
            }
            for (int p = 0; p < P; p++)
            {
                Span<float> dv = k.DV.AsSpan(p * Feature, Feature);
                for (int f = 0; f < Feature; f++) { float v = k.V[p * Feature + f]; dv[f] *= 1 - v * v; }
                Add(k.G[ValueBias], dv, 1);
                for (int s = 0; s < See; s++) Add(k.G[Value].AsSpan(s * Feature, Feature), dv, x[(p + s - See / 2 + P) % P]);
            }
        }

        void Learn(Work k, int rows, double rate)
        {
            // From "it should have looked more there" to the questions and keys that decide where to look.
            const int width = Heads * Key;
            var dq = new float[C * width];
            var dk = new float[P * width];
            for (int h = 0; h < Heads; h++)
                for (int c = 0; c < C; c++)
                {
                    int at = (h * C + c) * P;
                    float mean = Dot(look.AsSpan(at, P), k.DLook.AsSpan(at, P));
                    for (int p = 0; p < P; p++)
                    {
                        float d = look[at + p] * (k.DLook[at + p] - mean);
                        Add(dq.AsSpan((c * Heads + h) * Key, Key), keys.AsSpan((p * Heads + h) * Key, Key), d);
                        Add(dk.AsSpan((p * Heads + h) * Key, Key), queries.AsSpan((c * Heads + h) * Key, Key), d);
                    }
                }
            for (int c = 0; c < C; c++) for (int i = 0; i < Pos; i++) Add(k.G[Query].AsSpan(i * width, width), dq.AsSpan(c * width, width), cellPlace[c * Pos + i]);
            for (int p = 0; p < P; p++) for (int i = 0; i < Pos; i++) Add(k.G[Keys].AsSpan(i * width, width), dk.AsSpan(p * width, width), pixelPlace[p * Pos + i]);

            // Adam: like plain gradient descent, but every weight gets a step size that suits its own history.
            steps++;
            double fix = Math.Sqrt(1 - Math.Pow(0.999, steps)) / (1 - Math.Pow(0.9, steps));
            for (int n = 0; n < w.Length; n++)
                for (int i = 0; i < w[n].Length; i++)
                {
                    float g = k.G[n][i] / rows;
                    first[n][i] += 0.1f * (g - first[n][i]);
                    second[n][i] += 0.001f * (g * g - second[n][i]);
                    w[n][i] -= (float)(rate * fix * first[n][i] / (Math.Sqrt(second[n][i]) + 1e-8));
                }
            Look();
        }

        int[] order;
        int position;
        Work[] work;

        /// <summary>
        /// Trains until maxEpochs or the time is up, and carries on from there next time. The learning rate
        /// shrinks towards the planned number of epochs: big steps first, small ones to finish.
        /// </summary>
        public void TrainFor(Dataset data, int maxEpochs, double maxMilliseconds, double rate)
        {
            const int batch = 16, parts = 4;
            var clock = Stopwatch.StartNew();
            if (work == null)
            {
                work = new Work[parts];
                for (int t = 0; t < parts; t++) { work[t] = new Work(); for (int n = 0; n < w.Length; n++) work[t].G[n] = new float[w[n].Length]; }
            }
            while (Epoch < maxEpochs && clock.Elapsed.TotalMilliseconds < maxMilliseconds)
            {
                if (order == null || order.Length != data.Count) { order = Enumerable.Range(0, data.Count).ToArray(); position = 0; }
                if (position == 0) for (int i = order.Length - 1; i > 0; i--) { int j = random.Next(i + 1), t = order[i]; order[i] = order[j]; order[j] = t; }
                int from = position, to = Math.Min(position + batch, order.Length);
                Parallel.For(0, parts, t =>
                {
                    foreach (float[] g in work[t].G) Array.Clear(g, 0, g.Length);
                    Array.Clear(work[t].DLook, 0, work[t].DLook.Length);
                    for (int i = from + t; i < to; i += parts) Backward(data.Inputs[order[i]], data.Targets[order[i]], work[t]);
                });
                for (int t = 1; t < parts; t++)
                {
                    for (int n = 0; n < w.Length; n++) Add(work[0].G[n], work[t].G[n], 1);
                    Add(work[0].DLook, work[t].DLook, 1);
                }
                double done = (Epoch + (double)from / order.Length) / maxEpochs;
                Learn(work[0], to - from, rate * (1 - 0.95 * done));
                position = to;
                if (position == order.Length) { position = 0; Epoch++; }
            }
        }

        /// <summary>How far the planned training is, from 0 to 1.</summary>
        public double Progress(int maxEpochs) { return Math.Min(1, (Epoch + (order == null ? 0 : (double)position / order.Length)) / maxEpochs); }

        /// <summary>Compares the worked-out gradients with measured ones. Returns the largest relative gap.</summary>
        public double CheckGradients(float[] row, float[] map)
        {
            var k = new Work();
            for (int n = 0; n < w.Length; n++) k.G[n] = new float[w[n].Length];
            Backward(row, map, k);
            var before = new float[w.Length][];
            for (int n = 0; n < w.Length; n++) before[n] = (float[])w[n].Clone();
            Learn(k, 1, 0);
            double worst = 0;
            for (int n = 0; n < w.Length; n++)
                for (int i = 0; i < w[n].Length; i += Math.Max(1, w[n].Length / 7))
                {
                    const float e = 1e-2f;
                    w[n][i] = before[n][i] + e; Look(); double up = Cost(row, map);
                    w[n][i] = before[n][i] - e; Look(); double down = Cost(row, map);
                    w[n][i] = before[n][i];
                    double measured = (up - down) / (2 * e);
                    worst = Math.Max(worst, Math.Abs(measured - k.G[n][i]) / (Math.Abs(measured) + Math.Abs(k.G[n][i]) + 1e-3));
                }
            Look();
            return worst;
        }

        double Cost(float[] row, float[] map)
        {
            float[] y = Predict(row);
            double sum = 0;
            for (int c = 0; c < C; c++) sum -= Math.Log(Math.Max(1e-12, map[c] > 0.5f ? y[c] : 1 - y[c])) / C;
            return sum;
        }

        // ---- vector helpers ------------------------------------------------
        // These loops do nearly all the work, so they read memory without checking every step.
        // The lengths are checked once, on the first lines.

        static Vector<float> At(ref float from, int i) { return Unsafe.ReadUnaligned<Vector<float>>(ref Unsafe.As<float, byte>(ref Unsafe.Add(ref from, i))); }
        static void Put(ref float to, int i, Vector<float> v) { Unsafe.WriteUnaligned(ref Unsafe.As<float, byte>(ref Unsafe.Add(ref to, i)), v); }

        static void Add(Span<float> y, ReadOnlySpan<float> x, float scale)
        {
            if (x.Length < y.Length) throw new ArgumentException("Too few values to add.");
            ref float a = ref MemoryMarshal.GetReference(y), b = ref MemoryMarshal.GetReference(x);
            int i = 0, width = Vector<float>.Count;
            for (; i <= y.Length - width; i += width) Put(ref a, i, At(ref a, i) + At(ref b, i) * scale);
            for (; i < y.Length; i++) y[i] += scale * x[i];
        }

        static float Dot(ReadOnlySpan<float> a, ReadOnlySpan<float> b)
        {
            if (b.Length < a.Length) throw new ArgumentException("Too few values to multiply.");
            ref float x = ref MemoryMarshal.GetReference(a), y = ref MemoryMarshal.GetReference(b);
            int i = 0, width = Vector<float>.Count;
            var v = Vector<float>.Zero;
            for (; i <= a.Length - width; i += width) v += At(ref x, i) * At(ref y, i);
            float sum = Vector.Dot(v, Vector<float>.One);
            for (; i < a.Length; i++) sum += a[i] * b[i];
            return sum;
        }

        /// <summary>Adds every row to y, each as often as its share says.</summary>
        static void AddRows(Span<float> y, ReadOnlySpan<float> rows, ReadOnlySpan<float> shares)
        {
            if (rows.Length < shares.Length * y.Length) throw new ArgumentException("Too few rows.");
            ref float a = ref MemoryMarshal.GetReference(y), b = ref MemoryMarshal.GetReference(rows), s = ref MemoryMarshal.GetReference(shares);
            int i = 0, width = Vector<float>.Count;
            for (; i <= y.Length - width; i += width)
            {
                Vector<float> sum = At(ref a, i);
                for (int r = 0, at = i; r < shares.Length; r++, at += y.Length) sum += At(ref b, at) * Unsafe.Add(ref s, r);
                Put(ref a, i, sum);
            }
            for (; i < y.Length; i++) for (int r = 0; r < shares.Length; r++) y[i] += rows[r * y.Length + i] * shares[r];
        }

        /// <summary>The way back through attention: each pixel gets its share of the blame, and so does each look.</summary>
        static void Share(Span<float> blame, Span<float> lookBlame, ReadOnlySpan<float> said, ReadOnlySpan<float> shares, ReadOnlySpan<float> part)
        {
            int size = part.Length, width = Vector<float>.Count, i = 0;
            if (blame.Length < shares.Length * size || said.Length < shares.Length * size || lookBlame.Length < shares.Length) throw new ArgumentException("Too few pixels.");
            ref float d = ref MemoryMarshal.GetReference(blame), l = ref MemoryMarshal.GetReference(lookBlame), v = ref MemoryMarshal.GetReference(said), s = ref MemoryMarshal.GetReference(shares), g = ref MemoryMarshal.GetReference(part);
            for (; i <= size - width; i += width)
            {
                Vector<float> mine = At(ref g, i);
                for (int p = 0, at = i; p < shares.Length; p++, at += size)
                {
                    Put(ref d, at, At(ref d, at) + mine * Unsafe.Add(ref s, p));
                    Unsafe.Add(ref l, p) += Vector.Dot(At(ref v, at), mine);
                }
            }
            for (; i < size; i++) for (int p = 0; p < shares.Length; p++) { blame[p * size + i] += part[i] * shares[p]; lookBlame[p] += said[p * size + i] * part[i]; }
        }
    }
}
