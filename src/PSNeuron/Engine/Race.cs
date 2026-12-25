// Trains the same problem with several settings at once, so they can be compared fairly.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;

namespace PSNeuron
{
    public sealed class Lane
    {
        public string Label { get; set; }
        /// <summary>The same settings from several random starts, because one start can be lucky.</summary>
        public FastNetwork[] Networks { get; set; }

        /// <summary>The middle loss of all starts after each epoch. NaN once most have blown up.</summary>
        public double[] Curve()
        {
            int epochs = Networks.Min(n => n.LossHistory.Count);
            var line = new double[epochs];
            for (int e = 0; e < epochs; e++) line[e] = Middle(Networks.Select(n => n.LossHistory[e]));
            return line;
        }

        static double Middle(IEnumerable<double> values)
        {
            double[] v = values.Select(x => double.IsNaN(x) ? double.PositiveInfinity : x).OrderBy(x => x).ToArray();
            return double.IsInfinity(v[v.Length / 2]) ? double.NaN : v[v.Length / 2];
        }

        /// <summary>The network whose final loss is in the middle.</summary>
        public FastNetwork Typical()
        {
            return Networks.OrderBy(n => { double x = n.LossHistory.Count == 0 ? 0 : n.LossHistory[n.LossHistory.Count - 1]; return double.IsNaN(x) ? double.PositiveInfinity : x; }).ElementAt(Networks.Length / 2);
        }
    }

    public sealed class Race
    {
        public Dataset Data { get; private set; }
        public int Epochs { get; private set; }
        public List<Lane> Lanes { get; private set; }
        int next;

        public Race(Dataset data, int epochs) { Data = data; Epochs = epochs; Lanes = new List<Lane>(); }

        public double Progress
        {
            get
            {
                double done = 0, all = 0;
                foreach (Lane lane in Lanes)
                    foreach (FastNetwork n in lane.Networks) { done += Math.Min(n.Epoch, Epochs); all += Epochs; }
                return all == 0 ? 0 : done / all;
            }
        }

        /// <summary>Trains for about this long, keeping all lanes level. Returns true when everyone has finished.</summary>
        public bool Run(double milliseconds)
        {
            var all = Lanes.SelectMany(l => l.Networks).ToArray();
            var clock = Stopwatch.StartNew();
            int stride = Math.Max(1, Epochs / 60), idle = 0;
            while (idle < all.Length && clock.Elapsed.TotalMilliseconds < milliseconds)
            {
                FastNetwork n = all[next++ % all.Length];
                if (n.Epoch >= Epochs) { idle++; continue; }
                idle = 0;
                n.TrainFor(Data, Math.Min(stride, Epochs - n.Epoch), double.MaxValue);
            }
            return all.All(n => n.Epoch >= Epochs);
        }
    }
}
