// Measures how a network is doing, so advice can rest on numbers instead of rules of thumb.
using System;
using System.Collections.Generic;

namespace PSNeuron
{
    public sealed class Checkup
    {
        public double Loss { get; private set; }
        /// <summary>The loss of always giving the average answer, without looking at the inputs.</summary>
        public double GuessLoss { get; private set; }
        /// <summary>0 is no better than always giving the average answer, 1 is perfect.</summary>
        public double Learned { get { return GuessLoss <= 0 ? 0 : 1 - Loss / GuessLoss; } }
        public double Accuracy { get; private set; }
        /// <summary>Hidden neurons that say 0 for every row, which only happens with ReLU. They have stopped learning.</summary>
        public int Silent { get; private set; }
        /// <summary>Hidden neurons pushed so far along a flat part of their curve that they barely learn.</summary>
        public int Stuck { get; private set; }
        public int HiddenNeurons { get; private set; }

        /// <summary>Loss at the first epoch, a while ago, and now. The last two are averages.</summary>
        public double First { get; private set; }
        public double Before { get; private set; }
        public double Now { get; private set; }
        /// <summary>The typical size of a jump between two epochs, as a share of the loss.</summary>
        public double Jumpiness { get; private set; }
        /// <summary>The share of recent epochs that made the loss worse.</summary>
        public double Worse { get; private set; }

        public Checkup(FastNetwork net, Dataset data, int mostRows)
        {
            int step = Math.Max(1, data.Count / Math.Max(1, mostRows)), outputs = data.OutputCount;
            var rows = new List<int>();
            for (int r = 0; r < data.Count; r += step) rows.Add(r);
            var x = new float[rows.Count][];
            var y = new float[rows.Count][];
            var mean = new double[outputs];
            for (int k = 0; k < rows.Count; k++)
            {
                x[k] = data.Inputs[rows[k]];
                y[k] = data.Targets[rows[k]];
                for (int j = 0; j < outputs; j++) mean[j] += y[k][j] / (double)rows.Count;
            }
            var some = new Dataset(x, y);
            Loss = net.Loss(some);
            Accuracy = net.Accuracy(some);
            bool shares = net.OutputActivation == "Softmax";
            foreach (float[] t in y)
                for (int j = 0; j < outputs; j++)
                    GuessLoss += shares ? (t[j] > 0 ? -t[j] * Math.Log(Math.Max(1e-12, mean[j])) : 0)
                                        : (t[j] - mean[j]) * (t[j] - mean[j]) / outputs;
            GuessLoss /= rows.Count;
            LookAtNeurons(net, x);
            LookAtHistory(net.LossHistory);
        }

        void LookAtNeurons(FastNetwork net, float[][] inputs)
        {
            int hidden = net.LayerCount - 1;
            if (hidden < 1) return;
            var slope = new double[hidden][];
            for (int l = 0; l < hidden; l++) { slope[l] = new double[net.GetSizes()[l + 1]]; HiddenNeurons += slope[l].Length; }
            foreach (float[] row in inputs)
            {
                net.Predict(row);
                float[][] said = net.GetValues();
                for (int l = 0; l < hidden; l++)
                    for (int j = 0; j < slope[l].Length; j++)
                    {
                        float v = said[l + 1][j];
                        // As a share of the steepest the curve can be: 1/4 for sigmoid, 1 for the others.
                        slope[l][j] += net.Activation == "Sigmoid" ? 4 * v * (1 - v) : net.Activation == "tanh" ? 1 - v * v : net.Activation == "GELU" ? Math.Abs(net.SlopeOf(l, j)) : v > 0 ? 1 : 0;
                    }
            }
            foreach (double[] layer in slope)
                foreach (double s in layer)
                {
                    // Leaky ReLU keeps a slope everywhere, so none of its neurons is ever cut off.
                    if (net.Activation == "Leaky ReLU") continue;
                    if (net.Activation == "ReLU") { if (s == 0) Silent++; }
                    else if (s / inputs.Length < 0.05) Stuck++;
                }
        }

        void LookAtHistory(List<double> h)
        {
            if (h.Count == 0) return;
            int size = Math.Clamp(h.Count / 8, 1, 200);
            First = h[0];
            Now = Average(h, h.Count - size, size);
            Before = Average(h, Math.Max(0, h.Count - 2 * size), size);
            int from = Math.Max(1, h.Count - 60);
            for (int i = from; i < h.Count; i++)
            {
                Jumpiness += Math.Abs(h[i] - h[i - 1]) / Math.Max(1e-12, (h[i] + h[i - 1]) / 2) / (h.Count - from);
                if (h[i] > h[i - 1]) Worse += 1.0 / (h.Count - from);
            }
        }

        static double Average(List<double> h, int from, int count)
        {
            double sum = 0;
            for (int i = from; i < from + count; i++) sum += h[i];
            return sum / count;
        }
    }
}
