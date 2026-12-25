// The fast engine. It does exactly the same arithmetic as Classic/NeuralNetwork.ps1,
// written in C# with .NET's vector instructions. Read the Classic version to learn how
// it works; use this one when you want an answer quickly.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Numerics;

namespace PSNeuron
{
    /// <summary>Rows of inputs with the answers that go with them.</summary>
    public sealed class Dataset
    {
        public float[][] Inputs;
        public float[][] Targets;

        public Dataset(float[][] inputs, float[][] targets)
        {
            if (inputs == null || targets == null || inputs.Length == 0)
                throw new ArgumentException("A dataset needs at least one row.");
            if (inputs.Length != targets.Length)
                throw new ArgumentException("Inputs and targets must have the same number of rows.");
            for (int r = 0; r < inputs.Length; r++)
            {
                if (inputs[r] == null || targets[r] == null)
                    throw new ArgumentException("Row " + r + " is empty.");
                if (inputs[r].Length != inputs[0].Length || targets[r].Length != targets[0].Length)
                    throw new ArgumentException("Row " + r + " has a different width from the first row.");
                foreach (float v in inputs[r]) Check(v, r);
                foreach (float v in targets[r]) Check(v, r);
            }
            Inputs = inputs;
            Targets = targets;
        }

        static void Check(float v, int row)
        {
            if (float.IsNaN(v) || float.IsInfinity(v))
                throw new ArgumentException("Row " + row + " holds a value that is not a number.");
        }

        public int Count { get { return Inputs.Length; } }
        public int InputCount { get { return Inputs[0].Length; } }
        public int OutputCount { get { return Targets[0].Length; } }

        /// <summary>Rows start .. start + count - 1 as a new dataset.</summary>
        public Dataset Slice(int start, int count)
        {
            var x = new float[count][];
            var y = new float[count][];
            Array.Copy(Inputs, start, x, 0, count);
            Array.Copy(Targets, start, y, 0, count);
            return new Dataset(x, y);
        }
    }

    public sealed class FastNetwork
    {
        // Sizes = inputs, hidden layers..., outputs.
        // Weights[layer] holds one block per neuron: its input weights, then its bias.
        readonly int[] sizes;
        readonly float[][] weights;
        readonly float[][] values;
        readonly float[][] deltas;
        string activation = "Sigmoid";
        string outputActivation = "Sigmoid";
        Random random;
        int[] order;
        int position;

        public float LearningRate { get; set; }
        public int Epoch { get; private set; }
        public int Seed { get; private set; }
        public List<double> LossHistory { get; private set; }

        public FastNetwork(int[] layerSizes, string activation, string outputActivation, float learningRate, int seed)
        {
            if (layerSizes == null || layerSizes.Length < 2)
                throw new ArgumentException("A network needs at least an input size and an output size.");
            foreach (int n in layerSizes)
                if (n < 1) throw new ArgumentException("Every layer needs at least one neuron.");
            sizes = (int[])layerSizes.Clone();
            LearningRate = learningRate;
            LossHistory = new List<double>();
            Activation = activation;
            OutputActivation = outputActivation;
            weights = new float[sizes.Length - 1][];
            deltas = new float[sizes.Length - 1][];
            values = new float[sizes.Length][];
            values[0] = new float[sizes[0]];
            for (int l = 0; l < weights.Length; l++)
            {
                weights[l] = new float[sizes[l + 1] * (sizes[l] + 1)];
                deltas[l] = new float[sizes[l + 1]];
                values[l + 1] = new float[sizes[l + 1]];
            }
            Reset(seed);
        }

        public int LayerCount { get { return weights.Length; } }
        public int[] GetSizes() { return (int[])sizes.Clone(); }

        public string Activation
        {
            get { return activation; }
            set { activation = Normalize(value, false); }
        }

        public string OutputActivation
        {
            get { return outputActivation; }
            set { outputActivation = Normalize(value, true); }
        }

        static string Normalize(string name, bool output)
        {
            switch ((name ?? "").Trim().ToLowerInvariant())
            {
                case "sigmoid": return "Sigmoid";
                case "relu": return "ReLU";
                case "tanh": return "tanh";
                case "linear": if (output) return "Linear"; break;
                case "softmax": if (output) return "Softmax"; break;
            }
            throw new ArgumentException("Unsupported activation function: " + name +
                (output ? " (use Sigmoid, ReLU, tanh, Linear or Softmax)" : " (use Sigmoid, ReLU or tanh)"));
        }

        /// <summary>Starts again with new random weights.</summary>
        public void Reset(int seed)
        {
            Seed = seed;
            random = new Random(seed);
            for (int l = 0; l < weights.Length; l++)
                for (int j = 0; j < sizes[l + 1]; j++) RandomizeNeuron(l, j);
            Epoch = 0;
            order = null;
            position = 0;
            LossHistory.Clear();
        }

        /// <summary>Small layers start in -1..1. Wide layers start smaller so their sums don't saturate.</summary>
        public static float StartRange(int inputs, int outputs, string activation)
        {
            double r = Math.Sqrt(6.0 / (inputs + outputs)) * (activation == "Sigmoid" ? 4 : 1);
            return (float)Math.Min(1.0, r);
        }

        public void RandomizeNeuron(int layer, int neuron)
        {
            int n = sizes[layer] + 1;
            float r = StartRange(sizes[layer], sizes[layer + 1], ActivationOf(layer));
            for (int i = 0; i < n; i++)
                weights[layer][neuron * n + i] = (float)(random.NextDouble() * 2 - 1) * r;
        }

        string ActivationOf(int layer) { return layer == weights.Length - 1 ? outputActivation : activation; }

        // ---- weights -------------------------------------------------------

        int At(int layer, int neuron, int index)
        {
            if (layer < 0 || layer >= weights.Length) throw new ArgumentOutOfRangeException("layer");
            if (neuron < 0 || neuron >= sizes[layer + 1]) throw new ArgumentOutOfRangeException("neuron");
            if (index < 0 || index > sizes[layer]) throw new ArgumentOutOfRangeException("index");
            return neuron * (sizes[layer] + 1) + index;
        }

        /// <summary>Index sizes[layer] is the bias.</summary>
        public float GetWeight(int layer, int neuron, int index) { return weights[layer][At(layer, neuron, index)]; }
        public void SetWeight(int layer, int neuron, int index, float value) { weights[layer][At(layer, neuron, index)] = value; }

        public float[] GetNeuronWeights(int layer, int neuron)
        {
            var w = new float[sizes[layer] + 1];
            Array.Copy(weights[layer], At(layer, neuron, 0), w, 0, w.Length);
            return w;
        }

        public void SetNeuronWeights(int layer, int neuron, float[] w)
        {
            if (w == null || w.Length != sizes[layer] + 1)
                throw new ArgumentException("Weight count must be " + (sizes[layer] + 1) + " (inputs + bias).");
            Array.Copy(w, 0, weights[layer], At(layer, neuron, 0), w.Length);
        }

        public float[][] CloneWeights()
        {
            var copy = new float[weights.Length][];
            for (int l = 0; l < copy.Length; l++) copy[l] = (float[])weights[l].Clone();
            return copy;
        }

        public void RestoreWeights(float[][] saved)
        {
            if (saved == null || saved.Length != weights.Length)
                throw new ArgumentException("These weights belong to a network with a different shape.");
            for (int l = 0; l < weights.Length; l++)
                if (saved[l] == null || saved[l].Length != weights[l].Length)
                    throw new ArgumentException("These weights belong to a network with a different shape.");
            for (int l = 0; l < weights.Length; l++)
                Array.Copy(saved[l], weights[l], weights[l].Length);
        }

        /// <summary>
        /// Copies what two networks have in common. Each bias stays a bias, and connections
        /// from new neurons start at zero, so adding a neuron does not change the answers.
        /// </summary>
        public void CopyOverlap(FastNetwork old)
        {
            int layers = Math.Min(old.weights.Length, weights.Length);
            for (int l = 0; l < layers; l++)
            {
                // An old output layer only matches a new output layer.
                if ((l == old.weights.Length - 1) != (l == weights.Length - 1)) break;
                int inputs = Math.Min(old.sizes[l], sizes[l]);
                int neurons = Math.Min(old.sizes[l + 1], sizes[l + 1]);
                for (int j = 0; j < neurons; j++)
                {
                    for (int i = 0; i < sizes[l]; i++)
                        SetWeight(l, j, i, i < inputs ? old.GetWeight(l, j, i) : 0f);
                    SetWeight(l, j, sizes[l], old.GetWeight(l, j, old.sizes[l]));
                }
            }
        }

        // ---- forward pass --------------------------------------------------

        /// <summary>What every neuron said during the last Predict, inputs first.</summary>
        public float[][] GetValues()
        {
            var copy = new float[values.Length][];
            for (int l = 0; l < copy.Length; l++) copy[l] = (float[])values[l].Clone();
            return copy;
        }

        public float[] Predict(float[] input)
        {
            if (input == null || input.Length != sizes[0])
                throw new ArgumentException("This network expects " + sizes[0] + " inputs.");
            Forward(input);
            return (float[])values[values.Length - 1].Clone();
        }

        void Forward(float[] input)
        {
            Array.Copy(input, values[0], input.Length);
            for (int l = 0; l < weights.Length; l++)
            {
                int n = sizes[l];
                float[] result = values[l + 1];
                for (int j = 0; j < result.Length; j++)
                {
                    int at = j * (n + 1);
                    result[j] = Dot(weights[l].AsSpan(at, n), values[l]) + weights[l][at + n];
                }
                Activate(result, ActivationOf(l));
            }
        }

        static void Activate(float[] z, string kind)
        {
            switch (kind)
            {
                case "Sigmoid": for (int i = 0; i < z.Length; i++) z[i] = 1f / (1f + MathF.Exp(-z[i])); break;
                case "ReLU": for (int i = 0; i < z.Length; i++) z[i] = MathF.Max(0f, z[i]); break;
                case "tanh": for (int i = 0; i < z.Length; i++) z[i] = MathF.Tanh(z[i]); break;
                case "Softmax":
                    float max = float.MinValue, sum = 0;
                    for (int i = 0; i < z.Length; i++) max = MathF.Max(max, z[i]);
                    for (int i = 0; i < z.Length; i++) { z[i] = MathF.Exp(z[i] - max); sum += z[i]; }
                    for (int i = 0; i < z.Length; i++) z[i] /= sum;
                    break;
            }
        }

        static float Slope(float value, string kind)
        {
            switch (kind)
            {
                case "Sigmoid": return value * (1f - value);
                case "ReLU": return value > 0f ? 1f : 0f;
                case "tanh": return 1f - value * value;
                default: return 1f; // Linear, and Softmax with cross-entropy
            }
        }

        // ---- training ------------------------------------------------------

        public void TrainSample(float[] input, float[] target)
        {
            if (input == null || input.Length != sizes[0]) throw new ArgumentException("This network expects " + sizes[0] + " inputs.");
            if (target == null || target.Length != sizes[sizes.Length - 1]) throw new ArgumentException("This network expects " + sizes[sizes.Length - 1] + " targets.");
            Forward(input);
            int last = weights.Length - 1;
            float[] result = values[last + 1];
            for (int j = 0; j < result.Length; j++)
                deltas[last][j] = (result[j] - target[j]) * Slope(result[j], outputActivation);

            for (int l = last; l >= 0; l--)
            {
                int n = sizes[l];
                if (l > 0) Array.Clear(deltas[l - 1], 0, n);
                for (int j = 0; j < sizes[l + 1]; j++)
                {
                    float d = deltas[l][j];
                    int at = j * (n + 1);
                    Span<float> w = weights[l].AsSpan(at, n);
                    if (l > 0) AddScaled(deltas[l - 1], w, d);       // pass blame back, using the old weight
                    AddScaled(w, values[l], -LearningRate * d);     // then nudge the weight
                    weights[l][at + n] -= LearningRate * d;
                }
                if (l > 0)
                    for (int i = 0; i < n; i++) deltas[l - 1][i] *= Slope(values[l][i], activation);
            }
        }

        void Shuffle(int count)
        {
            if (order == null || order.Length != count)
            {
                order = new int[count];
                for (int i = 0; i < count; i++) order[i] = i;
            }
            for (int i = count - 1; i > 0; i--)
            {
                int k = random.Next(i + 1);
                int t = order[i]; order[i] = order[k]; order[k] = t;
            }
        }

        /// <summary>
        /// Trains until maxEpochs are finished or the time is up, and can stop part-way through
        /// an epoch and carry on next time. Returns the number of epochs finished.
        /// </summary>
        public int TrainFor(Dataset data, int maxEpochs, double maxMilliseconds)
        {
            CheckData(data);
            var clock = Stopwatch.StartNew();
            int finished = 0;
            while (finished < maxEpochs)
            {
                if (order == null || order.Length != data.Count || position >= order.Length)
                {
                    Shuffle(data.Count);
                    position = 0;
                }
                while (position < order.Length)
                {
                    int r = order[position++];
                    TrainSample(data.Inputs[r], data.Targets[r]);
                    if ((position & 7) == 0 && clock.Elapsed.TotalMilliseconds >= maxMilliseconds) break;
                }
                if (position < order.Length) return finished;
                finished++;
                Epoch++;
                LossHistory.Add(Loss(data));
                if (clock.Elapsed.TotalMilliseconds >= maxMilliseconds) break;
            }
            return finished;
        }

        /// <summary>Finishes exactly one epoch, including one that TrainFor left part-way.</summary>
        public double TrainEpoch(Dataset data)
        {
            TrainFor(data, 1, double.MaxValue);
            return LossHistory[LossHistory.Count - 1];
        }

        /// <summary>Lets another engine record an epoch it ran on these weights.</summary>
        public void RecordEpoch(double loss) { Epoch++; LossHistory.Add(loss); }

        void CheckData(Dataset data)
        {
            if (data.InputCount != sizes[0] || data.OutputCount != sizes[sizes.Length - 1])
                throw new ArgumentException("The data has " + data.InputCount + " inputs and " + data.OutputCount +
                    " targets per row, but the network expects " + sizes[0] + " and " + sizes[sizes.Length - 1] + ".");
        }

        /// <summary>Mean squared error, or cross-entropy when the output is Softmax. Lower is better.</summary>
        public double Loss(Dataset data)
        {
            CheckData(data);
            double total = 0;
            for (int r = 0; r < data.Count; r++)
            {
                Forward(data.Inputs[r]);
                total += SampleLoss(values[values.Length - 1], data.Targets[r]);
            }
            return total / data.Count;
        }

        double SampleLoss(float[] result, float[] target)
        {
            double sum = 0;
            if (outputActivation == "Softmax")
            {
                for (int j = 0; j < result.Length; j++) if (target[j] > 0) sum -= target[j] * Math.Log(Math.Max(1e-12, result[j]));
                return sum;
            }
            for (int j = 0; j < result.Length; j++) { double e = result[j] - target[j]; sum += e * e; }
            return sum / result.Length;
        }

        /// <summary>
        /// Share of rows answered correctly: the largest output for several outputs,
        /// or the same side of 0.5 for a single one.
        /// </summary>
        public double Accuracy(Dataset data)
        {
            CheckData(data);
            int right = 0;
            for (int r = 0; r < data.Count; r++)
            {
                Forward(data.Inputs[r]);
                float[] o = values[values.Length - 1], t = data.Targets[r];
                if (o.Length == 1 ? (o[0] >= 0.5f) == (t[0] >= 0.5f) : Largest(o) == Largest(t)) right++;
            }
            return (double)right / data.Count;
        }

        public static int Largest(float[] v)
        {
            int best = 0;
            for (int i = 1; i < v.Length; i++) if (v[i] > v[best]) best = i;
            return best;
        }

        // ---- vector helpers ------------------------------------------------

        static float Dot(ReadOnlySpan<float> a, ReadOnlySpan<float> b)
        {
            int i = 0, width = Vector<float>.Count;
            float sum = 0;
            if (a.Length >= width)
            {
                var v = Vector<float>.Zero;
                for (; i <= a.Length - width; i += width)
                    v += new Vector<float>(a.Slice(i)) * new Vector<float>(b.Slice(i));
                sum = Vector.Dot(v, Vector<float>.One);
            }
            for (; i < a.Length; i++) sum += a[i] * b[i];
            return sum;
        }

        static void AddScaled(Span<float> y, ReadOnlySpan<float> x, float scale)
        {
            int i = 0, width = Vector<float>.Count;
            var s = new Vector<float>(scale);
            for (; i <= y.Length - width; i += width)
                (new Vector<float>(y.Slice(i)) + new Vector<float>(x.Slice(i)) * s).CopyTo(y.Slice(i));
            for (; i < y.Length; i++) y[i] += scale * x[i];
        }
    }

    /// <summary>
    /// Turns pen strokes into the 8 x 8 grid the digits data uses: the drawing is fitted to a
    /// 32 x 32 square, then each cell counts how many of its 4 x 4 points are inked (0 to 16).
    /// </summary>
    public static class DigitGrid
    {
        public static float[] FromStrokes(float[][] strokes)
        {
            // Each stroke is x0, y0, x1, y1, ...
            var grid = new float[64];
            float left = float.MaxValue, top = float.MaxValue, right = float.MinValue, bottom = float.MinValue;
            if (strokes == null) return grid;
            foreach (var s in strokes)
                for (int i = 0; i + 1 < s.Length; i += 2)
                {
                    left = Math.Min(left, s[i]); right = Math.Max(right, s[i]);
                    top = Math.Min(top, s[i + 1]); bottom = Math.Max(bottom, s[i + 1]);
                }
            if (left > right) return grid;
            const float pen = 2.1f, span = 32 - 2 * pen;
            float scale = span / Math.Max(1e-3f, Math.Max(bottom - top, (right - left) * 1.15f));
            float dx = 16 - (left + right) / 2 * scale, dy = 16 - (top + bottom) / 2 * scale;
            for (int y = 0; y < 32; y++)
                for (int x = 0; x < 32; x++)
                    if (Inked(strokes, x + 0.5f, y + 0.5f, scale, dx, dy, pen * pen))
                        grid[y / 4 * 8 + x / 4] += 1f / 16f;
            return grid;
        }

        static bool Inked(float[][] strokes, float px, float py, float k, float dx, float dy, float reach)
        {
            foreach (var s in strokes)
            {
                for (int i = 0; i + 1 < s.Length; i += 2)
                {
                    float ax = s[i] * k + dx, ay = s[i + 1] * k + dy;
                    int n = i + 3 < s.Length ? i + 2 : i;
                    float vx = s[n] * k + dx - ax, vy = s[n + 1] * k + dy - ay;
                    float len = vx * vx + vy * vy;
                    float t = len < 1e-9f ? 0 : Math.Clamp(((px - ax) * vx + (py - ay) * vy) / len, 0f, 1f);
                    float ex = ax + t * vx - px, ey = ay + t * vy - py;
                    if (ex * ex + ey * ey <= reach) return true;
                }
            }
            return false;
        }
    }
}
